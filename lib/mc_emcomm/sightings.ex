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

  @doc """
  Stores the browser's one answer to the Geolocation prompt: a point, or that
  it was denied. A later answer changes nothing.

  The answer can take several seconds and the form does not wait for it, so a
  location that arrives after the submission is matched to an operation here,
  as of the time the form was submitted.
  """
  @spec record_geolocation(Sighting.t(), map()) ::
          {:ok, Sighting.t()} | {:error, Ecto.Changeset.t()}
  def record_geolocation(%Sighting{id: id}, attrs) do
    update_locked(id, fn
      %Sighting{point: nil, geo_denied: false, scrubbed_at: nil} = sighting ->
        with {:ok, sighting} <-
               sighting |> Sighting.geolocation_changeset(attrs) |> Repo.update(),
             do: match_operation(sighting)

      answered ->
        {:ok, answered}
    end)
  end

  # The location and the form arrive independently and each depends on
  # whether the other is already there, so both read the row under a lock.
  defp update_locked(id, fun) do
    Repo.transact(fn ->
      fun.(Repo.one!(from s in Sighting, where: s.id == ^id, lock: "FOR UPDATE"))
    end)
  end

  ## Update point 2 — form submit

  # The only fields the sighting form itself owns; see `submit/3`.
  @submitter_fields ~w(note claimed_responsibility)

  @doc """
  Applies the sighting-form submission: links the submitter's member profile
  (`current_member`, nil when the account has none), geofence-matches an
  active operation location when the sighting captured a point, and — for an
  approved member matched to a location — records `operation_attendance`
  with `source: :asset_checkin` carrying the `sighting_id`. A sighting is
  submitted once: submitting it again returns it as it is.

  The form names nobody: the submitter is the logged-in account, so no
  client-supplied value can credit another member with the sighting or the
  attendance.
  """
  @spec submit(Sighting.t(), map(), keyword()) ::
          {:ok, Sighting.t()} | {:error, Ecto.Changeset.t()}
  def submit(%Sighting{id: id}, attrs, opts \\ []) do
    member = opts[:current_member]

    submit_attrs =
      attrs
      |> Map.new(fn {k, v} -> {to_string(k), v} end)
      # `attrs` is the submitter's own form payload, which a client can shape
      # freely over the socket. Only the two fields the form owns survive;
      # everything else on the sighting is resolved here or is admin-only.
      |> Map.take(@submitter_fields)
      |> Map.merge(%{
        "submitted_at" => DateTime.utc_now(),
        "member_id" => member && member.id
      })

    update_locked(id, fn
      %Sighting{submitted_at: nil} = sighting ->
        with {:ok, sighting} <-
               sighting |> Sighting.submit_changeset(submit_attrs) |> Repo.update(),
             do: match_operation(sighting)

      submitted ->
        {:ok, submitted}
    end)
  end

  # Links a sighting that is both submitted and located to the operation
  # around it, and credits the submitter with attending.
  defp match_operation(%Sighting{point: %Geo.Point{}, submitted_at: %DateTime{} = at} = sighting) do
    case Operations.match_location(sighting.point, at) do
      {location, operation} ->
        sighting
        |> Sighting.match_changeset(operation.id, location.id)
        |> Repo.update()
        |> record_attendance()

      nil ->
        {:ok, sighting}
    end
  end

  defp match_operation(%Sighting{} = sighting), do: {:ok, sighting}

  defp record_attendance({:ok, %Sighting{member_id: member_id} = sighting})
       when not is_nil(member_id) do
    if Members.get_member!(member_id).status == :approved do
      Operations.record_attendance(sighting.operation_id, member_id, :asset_checkin,
        sighting_id: sighting.id,
        recorded_at: sighting.submitted_at
      )
    end

    {:ok, sighting}
  end

  defp record_attendance(result), do: result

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
