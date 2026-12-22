defmodule McEmcomm.Sightings do
  @moduledoc """
  The sighting-first QR flow (spec §9), recorded across three update points:

    * update point 0 — HTTP mount (disconnected render or a plug before it):
      `record_visit/2` creates the row from the logged-in user and request
      metadata.
    * update point 1 — socket connect: `record_client_env/2` then, after the
      browser Geolocation prompt resolves, `record_geolocation/2`.
    * update point 2 — form submit: `submit/3` links the submitter's member
      profile, geofence-matches an active operation location, and records
      `operation_attendance` for an approved member.

  Admin-only columns (identity/visit, client environment, geolocation) are
  gated at the query layer: `list_for_asset_member_view/1` selects only the
  submission fields members and admins may both see, plus the email and call
  sign of an approved submitter; `list_for_asset_admin_view/1` selects
  everything.
  """

  import Ecto.Query, warn: false

  alias McEmcomm.Accounts.User
  alias McEmcomm.Members
  alias McEmcomm.Members.Member
  alias McEmcomm.Operations
  alias McEmcomm.Repo
  alias McEmcomm.Sightings.Sighting

  ## Update point 0 — HTTP mount

  @doc """
  Records the visit of a logged-in `user` to an asset's sighting page. The
  page is behind authentication, so every sighting names the account that
  made it.
  """
  @spec record_visit(User.t(), map()) :: {:ok, Sighting.t()} | {:error, Ecto.Changeset.t()}
  def record_visit(%User{id: user_id}, attrs) do
    %Sighting{user_id: user_id}
    |> Sighting.visit_changeset(attrs)
    |> Repo.insert()
  end

  ## Update point 1 — socket connect

  def record_client_env(%Sighting{} = sighting, attrs) do
    sighting
    |> Sighting.client_env_changeset(attrs)
    |> Repo.update()
  end

  def record_geolocation(%Sighting{} = sighting, attrs) do
    sighting
    |> Sighting.geolocation_changeset(attrs)
    |> Repo.update()
  end

  ## Update point 2 — form submit

  # The only fields the sighting form itself owns; see `submit/3`.
  @submitter_fields ~w(note claimed_responsibility)

  @doc """
  Applies the sighting-form submission: links the submitter's member profile
  (`current_member`, nil when the account has none), geofence-matches an
  active operation location when the sighting captured a point, and — for an
  approved member matched to a location — records `operation_attendance`
  with `source: :asset_checkin` carrying the `sighting_id`.

  The form names nobody: the submitter is the logged-in account, so no
  client-supplied value can credit another member with the sighting or the
  attendance.
  """
  @spec submit(Sighting.t(), map(), keyword()) ::
          {:ok, Sighting.t()} | {:error, Ecto.Changeset.t()}
  def submit(%Sighting{} = sighting, attrs, opts \\ []) do
    matched_member = opts[:current_member]
    now = DateTime.utc_now()

    {operation_id, operation_location_id} = geofence_match(sighting, now)

    submit_attrs =
      attrs
      |> Map.new(fn {k, v} -> {to_string(k), v} end)
      # `attrs` is the submitter's own form payload, which a client can shape
      # freely over the socket. Only the two fields the form owns survive;
      # everything else on the sighting is resolved here or is admin-only.
      |> Map.take(@submitter_fields)
      |> Map.merge(%{
        "submitted_at" => now,
        "member_id" => matched_member && matched_member.id,
        "operation_id" => operation_id,
        "operation_location_id" => operation_location_id
      })

    sighting
    |> Sighting.submit_changeset(submit_attrs)
    |> Repo.update()
    |> maybe_record_attendance(matched_member, operation_id)
  end

  defp geofence_match(%Sighting{point: %Geo.Point{}} = sighting, at) do
    case Operations.match_location(sighting.point, at) do
      {location, operation} -> {operation.id, location.id}
      nil -> {nil, nil}
    end
  end

  defp geofence_match(_sighting, _at), do: {nil, nil}

  defp maybe_record_attendance(
         {:ok, sighting},
         %Members.Member{status: :approved} = member,
         operation_id
       )
       when not is_nil(operation_id) do
    Operations.record_attendance(operation_id, member.id, :asset_checkin,
      sighting_id: sighting.id,
      recorded_at: sighting.submitted_at
    )

    {:ok, sighting}
  end

  defp maybe_record_attendance(result, _member, _operation_id), do: result

  ## Reads

  def get!(id), do: Repo.get!(Sighting, id)

  @doc """
  The update-point-0 sighting of `asset_id` by `user`, looked up by the id
  and token `McEmcommWeb.Plugs.RecordSighting` put in the plug session.

  Returns nil unless all of them match: the token proves the session is the
  one the row was created for, the `asset_id` check stops a session carried
  over from an earlier scan attaching a submission to a different asset, and
  the user check stops one account finishing another's sighting.
  """
  @spec get_for_session(term(), term(), integer(), User.t()) :: Sighting.t() | nil
  def get_for_session(id, token, asset_id, %User{id: user_id})
      when is_integer(id) and is_binary(token) do
    with %Sighting{asset_id: ^asset_id, user_id: ^user_id} = sighting <- Repo.get(Sighting, id),
         true <- session_token_matches?(sighting, token) do
      sighting
    else
      _mismatch -> nil
    end
  end

  def get_for_session(_id, _token, _asset_id, _user), do: nil

  defp session_token_matches?(%Sighting{session_token: stored}, token) when is_binary(stored) do
    Plug.Crypto.secure_compare(token, stored)
  end

  defp session_token_matches?(_sighting, _token), do: false

  @doc "Admin-only mark of sighting legitimacy."
  def verify(%Sighting{} = sighting, verified) when is_boolean(verified) do
    sighting |> Ecto.Changeset.change(verified: verified) |> Repo.update()
  end

  @member_view_fields ~w(id asset_id submitted_at member_id claimed_responsibility
                          note verified operation_id operation_location_id inserted_at updated_at)a

  @doc """
  Member/admin-safe projection: maps that exclude identity/visit, client-env,
  and geolocation columns. `:email` and `:call_sign` come from the linked
  member as it is now, and are nil unless that member is approved.
  """
  def list_for_asset_member_view(asset_id) do
    Sighting
    |> where([s], s.asset_id == ^asset_id and not is_nil(s.submitted_at))
    |> join(:left, [s], m in Member, on: m.id == s.member_id and m.status == :approved)
    |> join(:left, [_s, m], u in User, on: u.id == m.user_id)
    |> order_by([s], desc: s.submitted_at)
    |> select([s], map(s, ^@member_view_fields))
    |> select_merge([_s, m, u], %{call_sign: m.call_sign, email: u.email})
    |> Repo.all()
  end

  @doc "Full projection with the visiting user and member (with its account), admin-only."
  def list_for_asset_admin_view(asset_id) do
    Sighting
    |> where([s], s.asset_id == ^asset_id)
    |> order_by([s], desc: s.visited_at)
    |> preload([:user, member: :user])
    |> Repo.all()
  end

  @doc """
  Located sightings (those with a geolocation point) for the admin map,
  newest first, with the visiting user and member preloaded. Options (mutually exclusive):

    * `limit: n` — only the n most recent
    * `since: %Date{}` — only those visited on or after that UTC date
  """
  def list_located_for_asset(asset_id, opts \\ []) do
    Sighting
    |> where([s], s.asset_id == ^asset_id and not is_nil(s.point))
    |> order_by([s], desc: s.visited_at)
    |> preload([:user, member: :user])
    |> located_filter(opts)
    |> Repo.all()
  end

  defp located_filter(query, limit: n), do: limit(query, ^n)

  defp located_filter(query, since: %Date{} = date) do
    cutoff = DateTime.new!(date, ~T[00:00:00], "Etc/UTC")
    where(query, [s], s.visited_at >= ^cutoff)
  end

  defp located_filter(query, []), do: query

  @doc "UTC date of the asset's most recent located sighting, or nil."
  def last_seen_on(asset_id) do
    Sighting
    |> where([s], s.asset_id == ^asset_id and not is_nil(s.point))
    |> order_by([s], desc: s.visited_at)
    |> limit(1)
    |> select([s], s.visited_at)
    |> Repo.one()
    |> case do
      nil -> nil
      visited_at -> DateTime.to_date(visited_at)
    end
  end

  ## Retention (§20)

  @doc "Scrubs raw telemetry from sightings visited before `cutoff`, setting `scrubbed_at`."
  def scrub_before(%DateTime{} = cutoff) do
    Sighting
    |> where([s], s.visited_at < ^cutoff and is_nil(s.scrubbed_at))
    |> Repo.all()
    |> Enum.each(fn sighting ->
      sighting |> Sighting.scrub_changeset() |> Repo.update()
    end)
  end
end
