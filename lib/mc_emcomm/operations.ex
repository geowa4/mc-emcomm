defmodule McEmcomm.Operations do
  @moduledoc """
  Operations, their named geofenced locations, attachments, GPX routes (§31),
  RSVPs, attendance, and radio plans (§35). An RSVP is a member's intent to attend, recorded before the
  operation ends; attendance is who actually showed up, RSVP or not.

  Geofence matching (§10 of the spec) queries `operation_locations` joined to
  operations whose `starts_at`/`ends_at` window contains the given time, using
  `ST_DWithin` on geography (meters) ordered by `ST_Distance`, limit 1.
  """

  import Ecto.Query, warn: false

  alias McEmcomm.Frequencies
  alias McEmcomm.Frequencies.Frequency
  alias McEmcomm.Gpx
  alias McEmcomm.Members
  alias McEmcomm.Members.Member
  alias McEmcomm.Operations.Operation
  alias McEmcomm.Operations.OperationAttachment
  alias McEmcomm.Operations.OperationAttendance
  alias McEmcomm.Operations.OperationLocation
  alias McEmcomm.Operations.OperationRoute
  alias McEmcomm.Operations.OperationRsvp
  alias McEmcomm.Operations.OperationTacticalCallSign
  alias McEmcomm.Operations.RadioPlan
  alias McEmcomm.Operations.RadioPlanChannel
  alias McEmcomm.Repo
  alias McEmcomm.Storage
  alias McEmcomm.TacticalCallSign

  ## Operations

  @doc """
  Lists operations, newest first. Options: `:visibility` keeps one visibility;
  `:active_at` keeps only operations whose `starts_at`..`ends_at` window
  contains the given `DateTime` (the ones a net may be assigned to).
  """
  def list_operations(opts \\ []) do
    Operation
    |> maybe_filter_visibility(opts[:visibility])
    |> maybe_filter_active_at(opts[:active_at])
    |> order_by([e], desc: e.starts_at)
    |> Repo.all()
  end

  defp maybe_filter_visibility(query, nil), do: query

  defp maybe_filter_visibility(query, visibility),
    do: where(query, [e], e.visibility == ^visibility)

  defp maybe_filter_active_at(query, nil), do: query

  defp maybe_filter_active_at(query, %DateTime{} = at),
    do: where(query, [e], e.starts_at <= ^at and e.ends_at >= ^at)

  @doc "Whether the operation's window contains `at` (defaults to now)."
  @spec active?(Operation.t(), DateTime.t()) :: boolean()
  def active?(%Operation{starts_at: starts_at, ends_at: ends_at}, at \\ DateTime.utc_now()) do
    DateTime.compare(starts_at, at) != :gt and DateTime.compare(ends_at, at) != :lt
  end

  @doc "Whether the operation with this id exists and is active at `at` (defaults to now)."
  @spec active_id?(term(), DateTime.t()) :: boolean()
  def active_id?(id, at \\ DateTime.utc_now()) do
    Operation
    |> where([e], e.id == ^id)
    |> maybe_filter_active_at(at)
    |> Repo.exists?()
  end

  @preloads [
    :locations,
    :attachments,
    :routes,
    attendance: :member,
    rsvps: :member,
    tactical_call_signs: :member,
    radio_plan: :channels
  ]

  def get_operation!(id) do
    Operation
    |> Repo.get!(id)
    |> Repo.preload(@preloads)
  end

  @doc "Like `get_operation!/1` but `nil` for an unknown id."
  def get_operation(id) do
    case Repo.get(Operation, id) do
      nil -> nil
      operation -> Repo.preload(operation, @preloads)
    end
  end

  def change_operation(%Operation{} = operation, attrs \\ %{}) do
    Operation.changeset(operation, attrs)
  end

  def create_operation(attrs), do: %Operation{} |> Operation.changeset(attrs) |> Repo.insert()

  def update_operation(%Operation{} = operation, attrs) do
    operation
    |> Operation.changeset(attrs)
    # The creator is fixed at creation, whatever the caller sends.
    |> Ecto.Changeset.delete_change(:created_by_id)
    |> Repo.update()
  end

  def delete_operation(%Operation{} = operation), do: Repo.delete(operation)

  ## Locations

  def change_operation_location(%OperationLocation{} = location, attrs \\ %{}) do
    OperationLocation.changeset(location, attrs)
  end

  def create_operation_location(attrs) do
    %OperationLocation{} |> OperationLocation.changeset(attrs) |> Repo.insert()
  end

  def update_operation_location(%OperationLocation{} = location, attrs) do
    location
    |> OperationLocation.changeset(attrs)
    # A location never moves to another operation, whatever the caller sends.
    |> Ecto.Changeset.delete_change(:operation_id)
    |> Repo.update()
  end

  def delete_operation_location(%OperationLocation{} = location), do: Repo.delete(location)

  @doc """
  Creates an operation together with its locations in one transaction. When
  exactly one location is given without a name, it defaults to
  `"Primary Site"`.
  """
  def create_operation_with_locations(operation_attrs, location_attrs_list) do
    location_attrs_list = default_single_location_name(location_attrs_list)

    operation_changeset = Operation.changeset(%Operation{}, operation_attrs)

    Ecto.Multi.new()
    |> Ecto.Multi.insert(:operation, operation_changeset)
    |> Ecto.Multi.run(:locations, fn repo, %{operation: operation} ->
      results =
        Enum.map(location_attrs_list, fn attrs ->
          %OperationLocation{}
          |> OperationLocation.changeset(Map.put(attrs, "operation_id", operation.id))
          |> repo.insert()
        end)

      case Enum.find(results, &match?({:error, _}, &1)) do
        nil -> {:ok, Enum.map(results, fn {:ok, l} -> l end)}
        error -> error
      end
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{operation: operation, locations: locations}} ->
        {:ok, %{operation | locations: locations}}

      {:error, _step, changeset, _} ->
        {:error, changeset}
    end
  end

  @doc """
  Creates a new operation from `source`, carrying over its locations,
  attachments, and routes in one transaction. `attrs` supplies the new title, description,
  window, and visibility (the window is never copied). Each attachment's object
  is copied to a fresh key so the two operations never share storage, and the
  copies are recorded as uploaded by `uploaded_by_id`. Routes are copied as
  stored (the file is not read again) and belong to the copied attachment.
  """
  def copy_operation(%Operation{} = source, attrs, uploaded_by_id) do
    source = Repo.preload(source, [:locations, :attachments, :routes])

    Ecto.Multi.new()
    |> Ecto.Multi.insert(:operation, Operation.changeset(%Operation{}, attrs))
    |> Ecto.Multi.run(:locations, fn repo, %{operation: operation} ->
      insert_all_or_error(source.locations, fn location ->
        %OperationLocation{}
        |> OperationLocation.changeset(%{
          operation_id: operation.id,
          name: location.name,
          point: location.point,
          geofence_radius_m: location.geofence_radius_m,
          notes: location.notes,
          position: location.position
        })
        |> repo.insert()
      end)
    end)
    |> Ecto.Multi.run(:attachments, fn repo, %{operation: operation} ->
      insert_all_or_error(source.attachments, fn attachment ->
        key = Storage.build_key("operation-attachments", attachment.filename)
        :ok = Storage.copy_object(attachment.key, key)

        %OperationAttachment{}
        |> OperationAttachment.changeset(%{
          operation_id: operation.id,
          key: key,
          filename: attachment.filename,
          content_type: attachment.content_type,
          description: attachment.description,
          uploaded_by_id: uploaded_by_id
        })
        |> repo.insert()
      end)
    end)
    |> Ecto.Multi.run(:routes, fn repo, %{operation: operation, attachments: attachments} ->
      copied_attachment_ids =
        source.attachments
        |> Enum.zip(attachments)
        |> Map.new(fn {original, copy} -> {original.id, copy.id} end)

      insert_all_or_error(source.routes, fn route ->
        %OperationRoute{
          operation_id: operation.id,
          attachment_id: Map.fetch!(copied_attachment_ids, route.attachment_id),
          name: route.name,
          position: route.position,
          path: route.path,
          length_m: route.length_m
        }
        |> OperationRoute.changeset()
        |> repo.insert()
      end)
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{operation: operation} = copied} ->
        {:ok,
         %{
           operation
           | locations: copied.locations,
             attachments: copied.attachments,
             routes: copied.routes
         }}

      {:error, _step, changeset, _} ->
        {:error, changeset}
    end
  end

  defp insert_all_or_error(items, insert) do
    Enum.reduce_while(items, {:ok, []}, fn item, {:ok, inserted} ->
      case insert.(item) do
        {:ok, record} -> {:cont, {:ok, [record | inserted]}}
        {:error, _} = error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, inserted} -> {:ok, Enum.reverse(inserted)}
      error -> error
    end
  end

  defp default_single_location_name([%{} = attrs]) do
    if Map.get(attrs, "name") in [nil, ""] do
      [Map.put(attrs, "name", "Primary Site")]
    else
      [attrs]
    end
  end

  defp default_single_location_name(list), do: list

  ## Attachments

  def change_operation_attachment(%OperationAttachment{} = attachment, attrs \\ %{}) do
    OperationAttachment.changeset(attachment, attrs)
  end

  def create_operation_attachment(attrs) do
    %OperationAttachment{} |> OperationAttachment.changeset(attrs) |> Repo.insert()
  end

  @doc "Deletes the attachment's record; routes read from it go with it (§31)."
  def delete_operation_attachment(%OperationAttachment{} = attachment),
    do: Repo.delete(attachment)

  ## GPX routes and waypoints (§31)

  # Douglas-Peucker tolerance in degrees, about 5 m here: a ride recorded at
  # one point per second shrinks to a few hundred points with no visible
  # change at street zoom.
  @simplify_tolerance_degrees 0.00005

  @doc "Whether the attachment is a GPX file, going by its file name."
  @spec gpx_attachment?(OperationAttachment.t()) :: boolean()
  def gpx_attachment?(%OperationAttachment{filename: filename}), do: Gpx.gpx_filename?(filename)

  @doc """
  Reads a GPX attachment from storage and replaces the routes drawn from it:
  one per `trk`/`rte`, named after the file when the file does not name it,
  simplified for the map. Running it again for the same attachment gives the
  same routes, so it is also how an admin gets the waypoint list back.

  Waypoints are returned, not saved — the admin chooses which become
  locations (`import_waypoints/3`). Each comes back with a usable name:
  unnamed ones are numbered and repeats within the file are told apart.

  `{:error, :unavailable}` when the object cannot be read and
  `{:error, :invalid_gpx}` when it is not GPX; neither touches existing routes.
  """
  @spec import_gpx(OperationAttachment.t()) ::
          {:ok, %{routes: [OperationRoute.t()], waypoints: [Gpx.waypoint()]}}
          | {:error, :unavailable | :invalid_gpx}
  def import_gpx(%OperationAttachment{} = attachment) do
    with {:ok, xml} <- read_attachment(attachment),
         {:ok, gpx} <- Gpx.parse(xml) do
      {:ok,
       %{
         routes: replace_routes(attachment, gpx.routes),
         waypoints: name_waypoints(gpx.waypoints)
       }}
    end
  end

  @doc """
  The waypoints of a GPX attachment, named as `import_gpx/1` names them. Only
  reads: the routes drawn from the file stay as they are.
  """
  @spec read_waypoints(OperationAttachment.t()) ::
          {:ok, [Gpx.waypoint()]} | {:error, :unavailable | :invalid_gpx}
  def read_waypoints(%OperationAttachment{} = attachment) do
    with {:ok, xml} <- read_attachment(attachment),
         {:ok, gpx} <- Gpx.parse(xml) do
      {:ok, name_waypoints(gpx.waypoints)}
    end
  end

  defp read_attachment(%OperationAttachment{key: key}) do
    case Storage.get_object(key) do
      {:ok, xml} when is_binary(xml) -> {:ok, xml}
      _unreadable -> {:error, :unavailable}
    end
  end

  defp replace_routes(attachment, parsed_routes) do
    {:ok, routes} =
      Repo.transaction(fn ->
        Repo.delete_all(where(OperationRoute, [r], r.attachment_id == ^attachment.id))

        first_position =
          Repo.aggregate(
            where(OperationRoute, [r], r.operation_id == ^attachment.operation_id),
            :count
          )

        parsed_routes
        |> Enum.with_index()
        |> Enum.each(fn {route, index} ->
          %OperationRoute{
            operation_id: attachment.operation_id,
            attachment_id: attachment.id,
            name: route_name(route, index, parsed_routes, attachment),
            position: first_position + index,
            path: %Geo.MultiLineString{coordinates: route.segments, srid: 4326}
          }
          |> OperationRoute.changeset()
          |> Repo.insert!()
        end)

        # The length is measured on the line as uploaded (both expressions
        # read the row's old `path`), then the stored line is simplified.
        Repo.update_all(
          from(r in OperationRoute,
            where: r.attachment_id == ^attachment.id,
            update: [
              set: [
                length_m: fragment("ST_Length(?)", r.path),
                path:
                  fragment(
                    "ST_Multi(ST_Simplify(?::geometry, ?, true))::geography",
                    r.path,
                    ^@simplify_tolerance_degrees
                  )
              ]
            ]
          ),
          []
        )

        Repo.all(
          from r in OperationRoute,
            where: r.attachment_id == ^attachment.id,
            order_by: [asc: r.position, asc: r.id]
        )
      end)

    routes
  end

  defp route_name(%{name: name}, _index, _routes, _attachment) when is_binary(name),
    do: String.slice(name, 0, OperationRoute.name_max_length())

  defp route_name(_route, _index, [_only], attachment), do: file_title(attachment)

  defp route_name(_route, index, _routes, attachment),
    do: "#{file_title(attachment)} #{index + 1}"

  # Leaves room for the " 12" a multi-route file's unnamed routes get.
  defp file_title(%OperationAttachment{filename: filename}),
    do: filename |> Path.rootname() |> String.slice(0, OperationRoute.name_max_length() - 10)

  # `operation_locations.name` is unique per operation, so two waypoints that
  # share a name in the file become "Rest Stop" and "Rest Stop (2)". No two
  # come back alike, so a name is enough to choose a waypoint by.
  defp name_waypoints(waypoints) do
    {named, _seen} =
      waypoints
      |> Enum.with_index(1)
      |> Enum.map_reduce(%{}, fn {waypoint, number}, seen ->
        base = String.slice(waypoint.name || "Waypoint #{number}", 0, 240)
        {name, seen} = unique_name(base, seen)
        {%{waypoint | name: name}, seen}
      end)

    named
  end

  # `seen` maps each name given out to the last number tried for it. The file
  # may itself name a waypoint "Rest Stop (2)", so a number can be taken.
  defp unique_name(base, seen) when is_map_key(seen, base) do
    number =
      (seen[base] + 1)
      |> Stream.iterate(&(&1 + 1))
      |> Enum.find(&(not is_map_key(seen, "#{base} (#{&1})")))

    name = "#{base} (#{number})"
    {name, seen |> Map.put(base, number) |> Map.put(name, 1)}
  end

  defp unique_name(base, seen), do: {base, Map.put(seen, base, 1)}

  @doc """
  Adds the chosen GPX waypoints to the operation as locations with the given
  geofence radius, after its existing ones; a waypoint's description becomes
  the location's notes. A waypoint whose name the operation already uses is
  skipped, so importing the same file twice adds nothing.
  """
  @spec import_waypoints(Operation.t(), [Gpx.waypoint()], term()) ::
          {:ok, %{added: non_neg_integer(), skipped: non_neg_integer()}}
          | {:error, Ecto.Changeset.t()}
  def import_waypoints(%Operation{} = operation, waypoints, geofence_radius_m) do
    first_position =
      Repo.aggregate(where(OperationLocation, [l], l.operation_id == ^operation.id), :count)

    Repo.transaction(fn ->
      waypoints
      |> Enum.with_index(first_position)
      |> Enum.map(fn {waypoint, position} ->
        insert_waypoint(operation, waypoint, position, geofence_radius_m)
      end)
      |> Enum.frequencies()
      |> then(&%{added: Map.get(&1, :added, 0), skipped: Map.get(&1, :skipped, 0)})
    end)
  end

  # With `on_conflict: :nothing` a skipped row comes back without an id.
  defp insert_waypoint(operation, waypoint, position, geofence_radius_m) do
    changeset =
      OperationLocation.changeset(%OperationLocation{}, %{
        operation_id: operation.id,
        name: waypoint.name,
        point: waypoint.point,
        geofence_radius_m: geofence_radius_m,
        notes: waypoint.description,
        position: position
      })

    case Repo.insert(changeset, on_conflict: :nothing, conflict_target: [:operation_id, :name]) do
      {:ok, %OperationLocation{id: nil}} -> :skipped
      {:ok, _location} -> :added
      {:error, changeset} -> Repo.rollback(changeset)
    end
  end

  ## Attendance

  def list_attendance(operation_id) do
    OperationAttendance
    |> where([a], a.operation_id == ^operation_id)
    |> preload(:member)
    |> Repo.all()
  end

  def change_attendance(%OperationAttendance{} = attendance, attrs \\ %{}) do
    OperationAttendance.changeset(attendance, attrs)
  end

  @doc """
  Records attendance if one doesn't already exist for this operation/member
  pair. Refuses with `{:error, :not_started}` before the operation's window
  opens; it stays open afterwards, for whoever records theirs late.

  Source `:admin` is an administrator recording somebody else, and is refused
  with `{:error, :not_approved}` unless that member is approved. The other
  sources record the person acting, whose approval the caller has checked.
  """
  @spec record_attendance(integer(), integer(), atom(), keyword()) ::
          {:ok, OperationAttendance.t()}
          | {:error, Ecto.Changeset.t() | :not_started | :not_approved}
  def record_attendance(operation_id, member_id, source, opts \\ []) do
    upcoming =
      from o in Operation, where: o.id == ^operation_id and o.starts_at > ^DateTime.utc_now()

    cond do
      Repo.exists?(upcoming) -> {:error, :not_started}
      not attendable?(source, member_id) -> {:error, :not_approved}
      true -> insert_attendance(operation_id, member_id, source, opts)
    end
  end

  defp attendable?(:admin, member_id),
    do: match?(%Member{status: :approved}, Members.get_member(member_id))

  defp attendable?(_source, _member_id), do: true

  defp insert_attendance(operation_id, member_id, source, opts) do
    attrs = %{
      operation_id: operation_id,
      member_id: member_id,
      source: source,
      sighting_id: opts[:sighting_id],
      recorded_at: opts[:recorded_at] || DateTime.utc_now()
    }

    %OperationAttendance{}
    |> OperationAttendance.changeset(attrs)
    |> Repo.insert(
      on_conflict: :nothing,
      conflict_target: [:operation_id, :member_id]
    )
  end

  ## RSVPs

  @doc "RSVPs for an operation with their members: going, maybe, then no, each by name."
  def list_rsvps(operation_id) do
    OperationRsvp
    |> where([r], r.operation_id == ^operation_id)
    |> preload(:member)
    |> Repo.all()
    |> sort_rsvps()
  end

  @doc "Orders member-preloaded RSVPs as `list_rsvps/1` does."
  def sort_rsvps(rsvps) do
    ranks = OperationRsvp.responses() |> Enum.with_index() |> Map.new()
    Enum.sort_by(rsvps, &{Map.fetch!(ranks, &1.response), &1.member.name})
  end

  @doc "The member's RSVP for the operation, or `nil`."
  def get_rsvp(operation_id, member_id) do
    Repo.get_by(OperationRsvp, operation_id: operation_id, member_id: member_id)
  end

  @doc "Counts RSVPs by response, with every response present (zero when none)."
  @spec rsvp_counts([OperationRsvp.t()]) :: %{OperationRsvp.response() => non_neg_integer()}
  def rsvp_counts(rsvps) do
    counts = Enum.frequencies_by(rsvps, & &1.response)
    Map.new(OperationRsvp.responses(), &{&1, Map.get(counts, &1, 0)})
  end

  def change_rsvp(%OperationRsvp{} = rsvp, attrs \\ %{}) do
    OperationRsvp.changeset(rsvp, attrs)
  end

  @doc """
  Records or replaces the member's RSVP for the operation. `attrs` carries the
  `response` (`yes`, `maybe`, `no`) and an optional `note`. Refuses with
  `{:error, :operation_ended}` once the operation's window has closed, since a
  reply to a finished operation means nothing; attendance covers that case.
  """
  @spec rsvp(Operation.t(), pos_integer(), map()) ::
          {:ok, OperationRsvp.t()} | {:error, Ecto.Changeset.t() | :operation_ended}
  def rsvp(%Operation{id: id}, member_id, attrs) do
    # The row, not the struct: the window may have changed since the page
    # holding the struct was opened.
    operation = Repo.get!(Operation, id)

    if ended?(operation) do
      {:error, :operation_ended}
    else
      now = DateTime.utc_now()

      %OperationRsvp{operation_id: operation.id, member_id: member_id, responded_at: now}
      |> OperationRsvp.changeset(attrs)
      |> Repo.insert(
        on_conflict: {:replace, [:response, :note, :responded_at, :updated_at]},
        conflict_target: [:operation_id, :member_id],
        returning: true
      )
    end
  end

  @doc "Whether the operation's window has opened, and maybe closed since (defaults to now)."
  @spec started?(Operation.t(), DateTime.t()) :: boolean()
  def started?(%Operation{starts_at: starts_at}, at \\ DateTime.utc_now()) do
    not DateTime.after?(starts_at, at)
  end

  @doc "Whether the operation's window has closed (defaults to now)."
  @spec ended?(Operation.t(), DateTime.t()) :: boolean()
  def ended?(%Operation{ends_at: ends_at}, at \\ DateTime.utc_now()) do
    DateTime.compare(ends_at, at) == :lt
  end

  ## Tactical call signs (§33)

  @doc "The operation's planned tactical call signs with their members, by tactical call sign."
  @spec list_tactical_call_signs(integer()) :: [OperationTacticalCallSign.t()]
  def list_tactical_call_signs(operation_id) do
    OperationTacticalCallSign
    |> where([t], t.operation_id == ^operation_id)
    |> order_by([t], asc: t.tactical_call_sign)
    |> preload(:member)
    |> Repo.all()
  end

  @doc "The planned tactical call signs of an operation as `%{member_id => tactical call sign}`."
  @spec tactical_call_signs_by_member(integer() | nil) :: %{integer() => String.t()}
  def tactical_call_signs_by_member(nil), do: %{}

  def tactical_call_signs_by_member(operation_id) do
    OperationTacticalCallSign
    |> where([t], t.operation_id == ^operation_id)
    |> select([t], {t.member_id, t.tactical_call_sign})
    |> Repo.all()
    |> Map.new()
  end

  @doc "The tactical call sign planned for the member on the operation, or `nil`."
  @spec planned_tactical_call_sign(integer() | nil, integer() | nil) :: String.t() | nil
  def planned_tactical_call_sign(operation_id, member_id)
      when is_integer(operation_id) and is_integer(member_id) do
    OperationTacticalCallSign
    |> where([t], t.operation_id == ^operation_id and t.member_id == ^member_id)
    |> select([t], t.tactical_call_sign)
    |> Repo.one()
  end

  def planned_tactical_call_sign(_operation_id, _member_id), do: nil

  def change_tactical_call_sign(%OperationTacticalCallSign{} = assignment, attrs \\ %{}) do
    OperationTacticalCallSign.changeset(assignment, attrs)
  end

  @doc """
  Plans `tactical_call_sign` for the member on the operation, replacing the
  one they had; a blank one removes it. A tactical call sign names one
  member per operation, compared without regard to case. The plan is copied
  onto check-ins as stations join a net assigned to the operation
  (`McEmcomm.Net.check_in/2`); changing it does not rename a station that is
  already on the air.
  """
  @spec set_tactical_call_sign(Operation.t(), integer(), String.t() | nil) ::
          {:ok, OperationTacticalCallSign.t() | nil} | {:error, Ecto.Changeset.t()}
  def set_tactical_call_sign(%Operation{} = operation, member_id, tactical_call_sign) do
    case TacticalCallSign.normalize(tactical_call_sign) do
      nil ->
        OperationTacticalCallSign
        |> where([t], t.operation_id == ^operation.id and t.member_id == ^member_id)
        |> Repo.delete_all()

        {:ok, nil}

      tactical ->
        %OperationTacticalCallSign{operation_id: operation.id, member_id: member_id}
        |> OperationTacticalCallSign.changeset(%{"tactical_call_sign" => tactical})
        |> Repo.insert(
          on_conflict: {:replace, [:tactical_call_sign, :updated_at]},
          conflict_target: [:operation_id, :member_id],
          returning: true
        )
    end
  end

  ## Radio plan, the ICS 205 (§35)

  @doc "The operation's radio plan with its channels in order, or `nil`."
  @spec get_radio_plan(integer()) :: RadioPlan.t() | nil
  def get_radio_plan(operation_id) do
    RadioPlan |> Repo.get_by(operation_id: operation_id) |> Repo.preload(:channels)
  end

  @doc "A plan not yet saved, for the operation's own window and without channels."
  @spec new_radio_plan(Operation.t()) :: RadioPlan.t()
  def new_radio_plan(%Operation{} = operation) do
    %RadioPlan{
      operation_id: operation.id,
      period_from: operation.starts_at,
      period_to: operation.ends_at,
      channels: []
    }
  end

  def change_radio_plan(%RadioPlan{} = plan, attrs \\ %{}), do: RadioPlan.changeset(plan, attrs)

  @doc "Saves the plan's details, creating the plan when the operation has none."
  @spec save_radio_plan(Operation.t(), map()) ::
          {:ok, RadioPlan.t()} | {:error, Ecto.Changeset.t()}
  def save_radio_plan(%Operation{} = operation, attrs) do
    changeset = RadioPlan.changeset(new_radio_plan(operation), attrs)

    # Checked first, so that a refused save leaves no empty plan behind.
    if changeset.valid? do
      operation |> ensure_radio_plan(%{}) |> RadioPlan.changeset(attrs) |> Repo.update()
    else
      Ecto.Changeset.apply_action(changeset, :update)
    end
  end

  # Two administrators may start the plan at once; both get the same one.
  defp ensure_radio_plan(operation, defaults) do
    operation
    |> new_radio_plan()
    |> RadioPlan.changeset(defaults)
    |> Repo.insert!(on_conflict: :nothing, conflict_target: :operation_id)

    get_radio_plan(operation.id)
  end

  @doc """
  Adds the frequencies to the end of the operation's plan, in the order of the
  frequency list, copying their details. Those already on the plan and unknown
  ids are skipped. `defaults` fills in the plan's details if this creates it.
  Returns how many were added.
  """
  @spec add_radio_plan_channels(Operation.t(), [integer()], map()) :: {:ok, non_neg_integer()}
  def add_radio_plan_channels(%Operation{} = operation, frequency_ids, defaults \\ %{}) do
    case Repo.all(from f in Frequency, where: f.id in ^frequency_ids) do
      [] ->
        {:ok, 0}

      frequencies ->
        Repo.transaction(fn ->
          operation
          |> ensure_radio_plan(defaults)
          |> lock_radio_plan()
          |> append_channels(frequencies)
        end)
    end
  end

  defp append_channels(plan, frequencies) do
    present = MapSet.new(plan.channels, & &1.frequency_id)

    frequencies
    |> Enum.reject(&(&1.id in present))
    |> Frequencies.sort()
    |> Enum.with_index(next_channel_position(plan.channels))
    |> Enum.map(fn {frequency, position} ->
      Repo.insert!(plan_channel(plan, frequency, position))
    end)
    |> length()
  end

  defp plan_channel(plan, frequency, position) do
    struct!(
      %RadioPlanChannel{radio_plan_id: plan.id, frequency_id: frequency.id, position: position},
      Map.take(frequency, Frequency.channel_fields())
    )
  end

  defp next_channel_position([]), do: 1
  defp next_channel_position(channels), do: List.last(channels).position + 1

  # Adding and moving read the positions before writing them.
  defp lock_radio_plan(%RadioPlan{id: id}) do
    RadioPlan
    |> where([p], p.id == ^id)
    |> lock("FOR UPDATE")
    |> Repo.one!()
    |> Repo.preload(:channels)
  end

  def change_radio_plan_channel(%RadioPlanChannel{} = channel, attrs \\ %{}) do
    RadioPlanChannel.changeset(channel, attrs)
  end

  @doc "Updates what is decided for the operation. The copied details do not change."
  @spec update_radio_plan_channel(RadioPlanChannel.t(), map()) ::
          {:ok, RadioPlanChannel.t()} | {:error, Ecto.Changeset.t()}
  def update_radio_plan_channel(%RadioPlanChannel{} = channel, attrs) do
    channel
    |> RadioPlanChannel.changeset(attrs)
    |> Repo.update(
      stale_error_field: :channel_name,
      stale_error_message: "is no longer on the plan"
    )
  end

  @doc "Takes the channel off the plan. One already removed is not an error."
  def remove_radio_plan_channel(%RadioPlanChannel{} = channel),
    do: Repo.delete(channel, allow_stale: true)

  @doc "Moves the channel one place `:up` or `:down`. At the end of the list it stays put."
  @spec move_radio_plan_channel(RadioPlan.t(), integer(), :up | :down) :: :ok
  def move_radio_plan_channel(%RadioPlan{} = plan, channel_id, direction) do
    {:ok, :ok} =
      Repo.transaction(fn ->
        ids = plan |> lock_radio_plan() |> Map.fetch!(:channels) |> Enum.map(& &1.id)
        index = Enum.find_index(ids, &(&1 == channel_id))
        target = index && if(direction == :up, do: index - 1, else: index + 1)

        if index && target in 0..(length(ids) - 1) do
          ids
          |> List.delete_at(index)
          |> List.insert_at(target, channel_id)
          |> renumber_channels()
        else
          :ok
        end
      end)

    :ok
  end

  defp renumber_channels(ids) do
    ids
    |> Enum.with_index(1)
    |> Enum.each(fn {id, position} ->
      Repo.update_all(from(c in RadioPlanChannel, where: c.id == ^id), set: [position: position])
    end)
  end

  ## Geofence matching (§10)

  @doc """
  Finds the nearest active operation location whose operation window
  (`starts_at`..`ends_at`) contains `at` and whose `geofence_radius_m`
  contains `point`. Returns `{operation_location, operation}` or `nil`.
  """
  @spec match_location(Geo.Point.t(), DateTime.t()) ::
          {OperationLocation.t(), Operation.t()} | nil
  def match_location(%Geo.Point{} = point, %DateTime{} = at) do
    query =
      from l in OperationLocation,
        join: e in Operation,
        on: e.id == l.operation_id,
        where: e.starts_at <= ^at and e.ends_at >= ^at,
        where: fragment("ST_DWithin(?, ?, ?)", l.point, ^point, l.geofence_radius_m),
        order_by: fragment("ST_Distance(?, ?)", l.point, ^point),
        limit: 1,
        select: {l, e}

    Repo.one(query)
  end
end
