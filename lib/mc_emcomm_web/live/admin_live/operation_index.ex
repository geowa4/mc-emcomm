defmodule McEmcommWeb.AdminLive.OperationIndex do
  use McEmcommWeb, :live_view

  alias McEmcomm.Members
  alias McEmcomm.Operations
  alias McEmcomm.Operations.Operation
  alias McEmcomm.Operations.OperationLocation
  alias McEmcomm.Operations.OperationTacticalCallSign
  alias McEmcomm.Storage
  alias McEmcomm.TacticalCallSign
  alias McEmcommWeb.MapHelpers
  alias McEmcommWeb.MemberHelpers
  alias McEmcommWeb.ParamHelpers

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(page_title: "Operations", operations: Operations.list_operations())
     |> allow_upload(:attachment, accept: :any, max_entries: 1, external: &presign_entry/2)}
  end

  @impl true
  def handle_params(params, _url, socket) do
    {:noreply, apply_action(socket, socket.assigns.live_action, params)}
  end

  defp apply_action(socket, :index, _params) do
    assign(socket, operation: nil, copy_source: nil, form: nil, location_form: nil)
  end

  defp apply_action(socket, :new, _params) do
    assign(socket,
      operation: %Operation{locations: [], attachments: []},
      copy_source: nil,
      form: to_form(Operations.change_operation(%Operation{})),
      location_form: nil
    )
  end

  # The new-operation form prefilled from an existing operation: everything
  # but the window carries over, and its locations and attachments are shown
  # so the admin can see what the copy will receive.
  defp apply_action(socket, :copy, %{"id" => id}) do
    source = Operations.get_operation!(id)

    prefill = %{
      "title" => source.title,
      "description" => source.description,
      "visibility" => source.visibility
    }

    assign(socket,
      operation: %Operation{locations: source.locations, attachments: source.attachments},
      copy_source: source,
      form: to_form(Operations.change_operation(%Operation{}, prefill)),
      location_form: nil
    )
  end

  defp apply_action(socket, :edit, %{"id" => id}) do
    operation = Operations.get_operation!(id)

    assign(socket,
      operation: operation,
      copy_source: nil,
      form: to_form(Operations.change_operation(operation)),
      location_form: to_form(Operations.change_operation_location(%OperationLocation{})),
      attachment_description: "",
      members: Members.list_members(status: :approved),
      tactical_form: tactical_form(),
      tactical_member_id: nil,
      pending_point: nil,
      pending_waypoints: nil,
      selected_waypoints: MapSet.new(),
      markers_json: markers_json(operation),
      tile_url: MapHelpers.tile_url()
    )
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active_net={@active_net}>
      <.header>
        Operations
        <:actions>
          <.link
            :if={@live_action == :index}
            navigate={~p"/admin/operations/new"}
            class="btn btn-primary"
          >
            New operation
          </.link>
          <.link
            :if={@live_action == :edit}
            id="radio-plan-link"
            navigate={~p"/admin/operations/#{@operation.id}/ics-205"}
            class="btn btn-secondary"
          >
            ICS 205
          </.link>
          <.link
            :if={@live_action == :edit}
            id="copy-operation"
            navigate={~p"/admin/operations/#{@operation.id}/copy"}
            class="btn btn-secondary"
          >
            Copy operation
          </.link>
        </:actions>
      </.header>

      <.table
        :if={@live_action == :index}
        id="operations"
        rows={@operations}
        row_click={fn e -> JS.navigate(~p"/admin/operations/#{e.id}/edit") end}
      >
        <:col :let={e} label="Title">
          <.link navigate={~p"/admin/operations/#{e.id}/edit"} class="link link-hover">
            {e.title}
          </.link>
        </:col>
        <:col :let={e} label="Starts">{Calendar.strftime(e.starts_at, "%Y-%m-%d %H:%M")}</:col>
        <:col :let={e} label="Visibility">{e.visibility}</:col>
        <:action :let={e}>
          <.link
            id={"copy-operation-#{e.id}"}
            navigate={~p"/admin/operations/#{e.id}/copy"}
            class="link link-hover"
            aria-label={"Copy #{e.title}"}
          >
            Copy
          </.link>
        </:action>
        <:action :let={e}>
          <button
            type="button"
            class="link link-hover"
            phx-click="delete"
            phx-value-id={e.id}
            data-confirm="Delete this operation?"
            aria-label={"Delete #{e.title}"}
          >
            Delete
          </button>
        </:action>
      </.table>

      <div :if={@live_action in [:new, :edit, :copy]} class="max-w-lg">
        <p :if={@copy_source} id="copy-source-note" class="mb-4 text-base-content/60">
          Copying <strong>{@copy_source.title}</strong>. The locations and attachments listed
          below are copied to the new operation, along with the routes drawn from its GPX
          attachments; set its start and end times.
        </p>

        <.form for={@form} id="operation-form" phx-change="validate" phx-submit="save">
          <.input field={@form[:title]} label="Title" required />
          <.input field={@form[:description]} type="textarea" label="Description" />
          <.input field={@form[:starts_at]} type="datetime-local" label="Starts at" required />
          <.input field={@form[:ends_at]} type="datetime-local" label="Ends at" required />
          <.input
            field={@form[:visibility]}
            type="select"
            label="Visibility"
            options={Enum.map(Operation.visibilities(), &{Phoenix.Naming.humanize(&1), &1})}
          />
          <.button phx-disable-with="Saving..." class="btn btn-primary mt-2">Save operation</.button>
        </.form>

        <div :if={@live_action == :copy}>
          <h2 class="text-lg font-semibold mt-8">Locations to copy</h2>
          <ul id="copy-locations" class="list bg-base-100 rounded-box border border-base-300 mt-2">
            <li :for={loc <- @operation.locations} class="list-row">
              <div class="list-col-grow">
                <strong>{loc.name}</strong> &middot; {loc.geofence_radius_m}m
              </div>
            </li>
            <li :if={@operation.locations == []} class="list-row text-base-content/60">
              No locations.
            </li>
          </ul>

          <h2 class="text-lg font-semibold mt-8">Attachments to copy</h2>
          <ul id="copy-attachments" class="list bg-base-100 rounded-box border border-base-300 mt-2">
            <li :for={att <- @operation.attachments} class="list-row">
              <div class="list-col-grow">
                <div class="font-semibold">{att.filename}</div>
                <div class="text-sm text-base-content/60">{att.description}</div>
              </div>
            </li>
            <li :if={@operation.attachments == []} class="list-row text-base-content/60">
              No attachments.
            </li>
          </ul>
        </div>

        <div :if={@live_action == :edit}>
          <h2 class="text-lg font-semibold mt-8">Locations</h2>
          <.map_picker
            id="location-map"
            label="New location map"
            point={pending_point(@pending_point)}
            tile_url={@tile_url}
            instructions="Click the map, or enter coordinates below, to place the point for the new location."
          />
          <p id="location-pending-point" class="text-sm text-base-content/60 mt-1" aria-live="polite">
            <%= if @pending_point do %>
              Point set to <span class="font-mono">({elem(@pending_point, 0)}, {elem(@pending_point, 1)})</span>.
            <% else %>
              No point set yet.
            <% end %>
          </p>

          <.form
            for={@location_form}
            id="location-form"
            phx-change="validate_location"
            phx-submit="add_location"
            class="mt-2 flex gap-2 items-end flex-wrap"
          >
            <.input field={@location_form[:name]} label="Name (blank = Primary Site)" />
            <.input
              field={@location_form[:geofence_radius_m]}
              type="number"
              label="Radius (m)"
            />
            <.button class="btn btn-secondary mb-3" disabled={is_nil(@pending_point)}>
              Add location
            </.button>
          </.form>

          <ul class="list bg-base-100 rounded-box border border-base-300 mt-2">
            <li :for={loc <- @operation.locations} class="list-row">
              <div class="list-col-grow">
                <strong>{loc.name}</strong> &middot; {loc.geofence_radius_m}m
              </div>
              <button
                type="button"
                class="link link-hover"
                phx-click="delete_location"
                phx-value-id={loc.id}
                data-confirm="Remove this location?"
                aria-label={"Remove #{loc.name}"}
              >
                Remove
              </button>
            </li>
          </ul>

          <h2 class="text-lg font-semibold mt-8">Attachments</h2>
          <form id="attachment-form" phx-change="validate_attachment" phx-submit="save_attachment">
            <div class="fieldset mb-2">
              <.upload_field upload={@uploads.attachment} label="File" />
            </div>
            <p id="attachment-gpx-note" class="text-sm text-base-content/60 mb-2">
              A GPX file (.gpx) also draws its routes on the operation map and offers its
              waypoints as locations. Members download the file exactly as uploaded: a recorded
              ride keeps its timestamps and any heart-rate or other sensor data, so upload a
              planned route or a cleaned export if that should stay private.
            </p>
            <.input
              name="description"
              value={@attachment_description}
              label="Description (required)"
              id="attachment-description"
            />
            <.button class="btn btn-secondary mt-2">Upload attachment</.button>
          </form>

          <ul class="list bg-base-100 rounded-box border border-base-300 mt-2">
            <li :for={att <- @operation.attachments} class="list-row">
              <div class="list-col-grow">
                <div class="font-semibold">{att.filename}</div>
                <div class="text-sm text-base-content/60">{att.description}</div>
              </div>
              <button
                :if={Operations.gpx_attachment?(att)}
                id={"read-gpx-#{att.id}"}
                type="button"
                class="link link-hover"
                phx-click="read_gpx"
                phx-value-id={att.id}
                phx-disable-with="Reading..."
                aria-label={"Read routes and waypoints from #{att.filename} again"}
              >
                Read GPX again
              </button>
              <button
                type="button"
                class="link link-hover"
                phx-click="delete_attachment"
                phx-value-id={att.id}
                data-confirm={delete_attachment_confirmation(att)}
                aria-label={"Delete #{att.filename}"}
              >
                Delete
              </button>
            </li>
          </ul>

          <form
            :if={@pending_waypoints}
            id="waypoint-import-form"
            phx-change="select_waypoints"
            phx-submit="import_waypoints"
            class="mt-4 rounded-box border border-base-300 p-4"
            aria-labelledby="waypoint-import-heading"
          >
            <h3 id="waypoint-import-heading" class="font-semibold">
              Waypoints in {@pending_waypoints.filename}
            </h3>
            <p class="text-sm text-base-content/60 mt-1">
              Choose the waypoints to add as locations. Some apps export every turn as a
              waypoint, so nothing is added until you choose it.
            </p>
            <div class="mt-2 flex gap-4 text-sm">
              <button
                id="waypoints-select-all"
                type="button"
                class="link"
                phx-click="select_all_waypoints"
              >
                Select all
              </button>
              <button
                id="waypoints-select-none"
                type="button"
                class="link"
                phx-click="select_no_waypoints"
              >
                Select none
              </button>
            </div>
            <input type="hidden" name="waypoints[]" value="" />
            <ul id="waypoint-import-list" class="mt-2 space-y-1">
              <li
                :for={{waypoint, index} <- Enum.with_index(@pending_waypoints.waypoints)}
                id={"waypoint-#{index}"}
              >
                <label class="flex items-start gap-2 text-sm">
                  <input
                    type="checkbox"
                    id={"waypoint-#{index}-checkbox"}
                    name="waypoints[]"
                    value={index}
                    class="checkbox checkbox-sm mt-0.5"
                    checked={
                      index in @selected_waypoints and not location_name_taken?(@operation, waypoint)
                    }
                    disabled={location_name_taken?(@operation, waypoint)}
                  />
                  <span>
                    <strong>{waypoint.name}</strong>
                    <span class="font-mono text-base-content/60">
                      ({MapHelpers.lat(waypoint.point)}, {MapHelpers.lng(waypoint.point)})
                    </span>
                    <span :if={waypoint.description} class="text-base-content/60">
                      &mdash; {waypoint.description}
                    </span>
                    <span
                      :if={location_name_taken?(@operation, waypoint)}
                      id={"waypoint-#{index}-taken"}
                      class="badge badge-sm badge-ghost"
                    >
                      already a location
                    </span>
                  </span>
                </label>
              </li>
            </ul>
            <.input
              type="number"
              id="waypoint-radius"
              name="geofence_radius_m"
              label="Geofence radius for these locations (m)"
              value={@pending_waypoints.radius}
              min="1"
              required
            />
            <div class="flex gap-4 items-center">
              <.button id="waypoint-import-submit" class="btn btn-secondary">
                Add selected as locations
              </.button>
              <button
                id="waypoint-import-dismiss"
                type="button"
                class="link"
                phx-click="dismiss_waypoints"
              >
                Add none
              </button>
            </div>
          </form>

          <h2 class="text-lg font-semibold mt-8">Routes</h2>
          <p class="text-sm text-base-content/60">
            Read from the GPX attachments above and drawn on the operation map for members.
            Delete the attachment to remove its routes.
          </p>
          <ul id="operation-routes" class="list bg-base-100 rounded-box border border-base-300 mt-2">
            <li :for={route <- @operation.routes} id={"operation-route-#{route.id}"} class="list-row">
              <div class="list-col-grow">
                <strong>{route.name}</strong>
                &middot; {MapHelpers.distance_label(route.length_m)}
                <div class="text-sm text-base-content/60">
                  {route_filename(@operation, route)}
                </div>
              </div>
            </li>
            <li
              :if={@operation.routes == []}
              id="operation-routes-empty"
              class="list-row text-base-content/60"
            >
              No routes. Upload a GPX file as an attachment to add one.
            </li>
          </ul>

          <h2 class="text-lg font-semibold mt-8">Tactical call signs</h2>
          <p class="text-sm text-base-content/60">
            What a member is called on the net for this operation, such as SAG1 or Rest Stop 2.
            A member takes theirs when they check in to a net assigned to this operation; net
            control can still change it there. Changing it here does not rename a station that
            is already on the air.
          </p>
          <.form
            for={@tactical_form}
            id="tactical-form"
            phx-change="validate_tactical"
            phx-submit="set_tactical"
            class="flex flex-wrap gap-2 items-end mt-2"
          >
            <.input
              type="select"
              id="tactical-member"
              name="member_id"
              value={@tactical_member_id}
              label="Member"
              prompt="Choose a member"
              options={MemberHelpers.options(@members)}
              required
            />
            <.input
              field={@tactical_form[:tactical_call_sign]}
              id="tactical-call-sign"
              label="Tactical call sign"
              maxlength={TacticalCallSign.max_length()}
              autocomplete="off"
              required
            />
            <.button class="btn btn-secondary mb-3">Assign</.button>
          </.form>
          <ul
            id="tactical-call-signs"
            class="list bg-base-100 rounded-box border border-base-300 mt-2"
          >
            <li
              :for={t <- @operation.tactical_call_signs}
              id={"tactical-call-sign-#{t.id}"}
              class="list-row items-center"
            >
              <div class="list-col-grow">
                <strong>{t.tactical_call_sign}</strong> &middot; {MemberHelpers.label(t.member)}
              </div>
              <button
                id={"remove-tactical-#{t.id}"}
                type="button"
                phx-click="remove_tactical"
                phx-value-id={t.id}
                class="btn btn-ghost btn-xs"
                aria-label={"Remove tactical call sign #{t.tactical_call_sign}"}
              >
                Remove
              </button>
            </li>
            <li
              :if={@operation.tactical_call_signs == []}
              id="tactical-call-signs-empty"
              class="list-row text-base-content/60"
            >
              No tactical call signs assigned.
            </li>
          </ul>
        </div>

        <.link navigate={~p"/admin/operations"} class="link mt-6 inline-block">&larr; Back to operations</.link>
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def handle_event("validate", %{"operation" => params}, socket) do
    form =
      socket.assigns.operation
      |> Operations.change_operation(params)
      |> Map.put(:action, :validate)
      |> to_form()

    {:noreply, assign(socket, form: form)}
  end

  def handle_event("save", %{"operation" => params}, socket) do
    save_operation(socket, socket.assigns.live_action, params)
  end

  def handle_event("delete", %{"id" => id}, socket) do
    Operations.get_operation!(id) |> Operations.delete_operation()
    {:noreply, assign(socket, operations: Operations.list_operations())}
  end

  def handle_event("point_selected", params, socket) do
    case MapHelpers.parse_coordinates(params) do
      {:ok, point} ->
        {:noreply, assign(socket, pending_point: {MapHelpers.lat(point), MapHelpers.lng(point)})}

      :error ->
        {:noreply, put_flash(socket, :error, MapHelpers.invalid_coordinates_message())}
    end
  end

  # The typed-coordinates alternative to clicking the map.
  def handle_event("set_point", params, socket) do
    case MapHelpers.parse_coordinates(params) do
      {:ok, point} ->
        {:noreply,
         socket
         |> assign(pending_point: {MapHelpers.lat(point), MapHelpers.lng(point)})
         |> MapHelpers.push_point("location-map", point)}

      :error ->
        {:noreply, put_flash(socket, :error, MapHelpers.invalid_coordinates_message())}
    end
  end

  # This and the other two forms below the operation's own keep what was typed,
  # so that emptying them after a save is a change LiveView sends to the
  # browser. Errors wait for the submit.
  def handle_event("validate_location", %{"operation_location" => params}, socket) do
    changeset = Operations.change_operation_location(%OperationLocation{}, params)
    {:noreply, assign(socket, location_form: to_form(changeset))}
  end

  def handle_event("add_location", %{"operation_location" => params}, socket) do
    operation = socket.assigns.operation
    {lat, lng} = socket.assigns[:pending_point] || {nil, nil}

    name =
      case params["name"] do
        "" -> if operation.locations == [], do: "Primary Site", else: nil
        name -> name
      end

    attrs = %{
      "operation_id" => operation.id,
      "name" => name,
      "geofence_radius_m" => params["geofence_radius_m"],
      "point" => lat && lng && McEmcommWeb.MapHelpers.point(lat, lng)
    }

    case Operations.create_operation_location(attrs) do
      {:ok, _location} ->
        operation = Operations.get_operation!(operation.id)

        {:noreply,
         assign(socket,
           operation: operation,
           markers_json: markers_json(operation),
           location_form: to_form(Operations.change_operation_location(%OperationLocation{})),
           pending_point: nil
         )}

      {:error, changeset} ->
        {:noreply, assign(socket, location_form: to_form(changeset))}
    end
  end

  def handle_event("validate_tactical", params, socket) do
    attrs = Map.get(params, "operation_tactical_call_sign", %{})
    changeset = Operations.change_tactical_call_sign(%OperationTacticalCallSign{}, attrs)

    {:noreply,
     assign(socket,
       tactical_form: to_form(changeset),
       tactical_member_id: ParamHelpers.id(params["member_id"])
     )}
  end

  def handle_event("set_tactical", %{"member_id" => member_id} = params, socket) do
    operation = socket.assigns.operation
    member_id = ParamHelpers.id(member_id)
    tactical = get_in(params, ["operation_tactical_call_sign", "tactical_call_sign"])

    with %{id: member_id} <- Enum.find(socket.assigns.members, &(&1.id == member_id)),
         {:ok, %OperationTacticalCallSign{}} <-
           Operations.set_tactical_call_sign(operation, member_id, tactical) do
      {:noreply,
       assign(socket,
         operation: Operations.get_operation!(operation.id),
         tactical_form: tactical_form(),
         tactical_member_id: nil
       )}
    else
      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply,
         assign(socket, tactical_form: to_form(changeset), tactical_member_id: member_id)}

      # No member chosen, or a blank tactical call sign: the fields are required.
      _incomplete ->
        {:noreply, put_flash(socket, :error, "Choose a member and enter a tactical call sign.")}
    end
  end

  def handle_event("remove_tactical", %{"id" => id}, socket) do
    operation = socket.assigns.operation
    id = ParamHelpers.id(id)

    case Enum.find(operation.tactical_call_signs, &(&1.id == id)) do
      nil -> :ok
      assignment -> Operations.set_tactical_call_sign(operation, assignment.member_id, nil)
    end

    {:noreply, assign(socket, operation: Operations.get_operation!(operation.id))}
  end

  def handle_event("delete_location", %{"id" => id}, socket) do
    operation = socket.assigns.operation
    id = ParamHelpers.id(id)
    location = Enum.find(operation.locations, &(&1.id == id))
    location && Operations.delete_operation_location(location)
    operation = Operations.get_operation!(operation.id)
    {:noreply, assign(socket, operation: operation, markers_json: markers_json(operation))}
  end

  def handle_event("delete_attachment", %{"id" => id}, socket) do
    operation = socket.assigns.operation
    id = ParamHelpers.id(id)
    att = Enum.find(operation.attachments, &(&1.id == id))
    att && Operations.delete_operation_attachment(att)

    {:noreply,
     socket
     |> assign(operation: Operations.get_operation!(operation.id))
     |> forget_waypoints_of(att)}
  end

  # Reads a GPX attachment again: its routes are replaced by what the file
  # holds and its waypoints are offered once more (§31).
  def handle_event("read_gpx", %{"id" => id}, socket) do
    id = ParamHelpers.id(id)

    case Enum.find(socket.assigns.operation.attachments, &(&1.id == id)) do
      nil -> {:noreply, put_flash(socket, :error, "That attachment is no longer available.")}
      attachment -> {:noreply, read_gpx(socket, attachment)}
    end
  end

  def handle_event("select_waypoints", params, socket) do
    {:noreply, assign(socket, selected_waypoints: chosen_waypoints(params))}
  end

  def handle_event("select_all_waypoints", _params, socket) do
    count = length(socket.assigns.pending_waypoints.waypoints)
    {:noreply, assign(socket, selected_waypoints: MapSet.new(0..(count - 1)//1))}
  end

  def handle_event("select_no_waypoints", _params, socket) do
    {:noreply, assign(socket, selected_waypoints: MapSet.new())}
  end

  def handle_event("dismiss_waypoints", _params, socket) do
    {:noreply, assign(socket, pending_waypoints: nil, selected_waypoints: MapSet.new())}
  end

  def handle_event("import_waypoints", params, socket) do
    %{operation: operation, pending_waypoints: pending} = socket.assigns
    selected = chosen_waypoints(params)

    chosen =
      pending.waypoints
      |> Enum.with_index()
      |> Enum.filter(fn {_waypoint, index} -> index in selected end)
      |> Enum.map(fn {waypoint, _index} -> waypoint end)

    case {chosen, Operations.import_waypoints(operation, chosen, params["geofence_radius_m"])} do
      {[], _nothing_to_add} ->
        {:noreply,
         socket
         |> assign(selected_waypoints: selected)
         |> put_flash(:error, "Select at least one waypoint, or choose Add none.")}

      {_chosen, {:ok, %{added: added, skipped: skipped}}} ->
        operation = Operations.get_operation!(operation.id)

        {:noreply,
         socket
         |> put_flash(:info, waypoints_added_message(added, skipped))
         |> assign(
           operation: operation,
           markers_json: markers_json(operation),
           pending_waypoints: nil,
           selected_waypoints: MapSet.new()
         )}

      {_chosen, {:error, %Ecto.Changeset{}}} ->
        {:noreply,
         socket
         |> assign(
           selected_waypoints: selected,
           pending_waypoints: %{pending | radius: params["geofence_radius_m"]}
         )
         |> put_flash(:error, "Enter a geofence radius of at least 1 meter.")}
    end
  end

  def handle_event("validate_attachment", params, socket) do
    {:noreply, assign(socket, attachment_description: params["description"] || "")}
  end

  def handle_event("save_attachment", %{"description" => description}, socket) do
    operation = socket.assigns.operation
    socket = assign(socket, attachment_description: description)

    uploaded =
      consume_uploaded_entries(socket, :attachment, fn %{key: key}, entry ->
        {:ok, %{key: key, filename: entry.client_name, content_type: entry.client_type}}
      end)

    case uploaded do
      [%{key: key, filename: filename, content_type: content_type}] ->
        attrs = %{
          operation_id: operation.id,
          key: key,
          filename: filename,
          content_type: content_type(filename, content_type),
          description: description,
          uploaded_by_id: socket.assigns.current_scope.user.id
        }

        case Operations.create_operation_attachment(attrs) do
          {:ok, attachment} ->
            {:noreply,
             socket |> assign(attachment_description: "") |> attachment_saved(attachment)}

          {:error, changeset} ->
            {:noreply,
             put_flash(socket, :error, "Attachment error: #{inspect(changeset.errors)}")}
        end

      [] ->
        {:noreply, put_flash(socket, :error, "Choose a file first.")}
    end
  end

  defp save_operation(socket, :new, params) do
    params = Map.put(params, "created_by_id", socket.assigns.current_scope.user.id)

    case Operations.create_operation(params) do
      {:ok, operation} ->
        {:noreply,
         socket
         |> put_flash(:info, "Operation created.")
         |> push_navigate(to: ~p"/admin/operations/#{operation.id}/edit")}

      {:error, changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  defp save_operation(socket, :copy, params) do
    user_id = socket.assigns.current_scope.user.id
    params = Map.put(params, "created_by_id", user_id)

    case Operations.copy_operation(socket.assigns.copy_source, params, user_id) do
      {:ok, operation} ->
        {:noreply,
         socket
         |> put_flash(:info, "Operation created.")
         |> push_navigate(to: ~p"/admin/operations/#{operation.id}/edit")}

      {:error, changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  defp save_operation(socket, :edit, params) do
    case Operations.update_operation(socket.assigns.operation, params) do
      {:ok, operation} ->
        {:noreply,
         socket
         |> put_flash(:info, "Operation updated.")
         |> assign(
           operation: Operations.get_operation!(operation.id),
           form: to_form(Operations.change_operation(operation))
         )}

      {:error, changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  # A GPX file is read as soon as it is saved (§31); any other file is only listed.
  defp attachment_saved(socket, attachment) do
    if Operations.gpx_attachment?(attachment),
      do: read_gpx(socket, attachment),
      else: assign(socket, operation: Operations.get_operation!(attachment.operation_id))
  end

  # Reloads the operation either way: on success the routes are new, and on
  # failure the file is still an attachment.
  defp read_gpx(socket, attachment) do
    socket =
      case Operations.import_gpx(attachment) do
        {:ok, %{routes: routes, waypoints: waypoints}} ->
          socket
          |> put_flash(:info, gpx_read_message(attachment, routes, waypoints))
          |> offer_waypoints(attachment, waypoints)

        {:error, :invalid_gpx} ->
          put_flash(
            socket,
            :error,
            "#{attachment.filename} is saved as an attachment, but it could not be read as " <>
              "a GPX file, so no routes were drawn from it."
          )

        {:error, :unavailable} ->
          put_flash(
            socket,
            :error,
            "#{attachment.filename} is saved as an attachment, but it could not be fetched " <>
              "from storage to read its routes. Use \"Read GPX again\" to retry."
          )
      end

    assign(socket, operation: Operations.get_operation!(attachment.operation_id))
  end

  defp offer_waypoints(socket, _attachment, []),
    do: assign(socket, pending_waypoints: nil, selected_waypoints: MapSet.new())

  # Everything starts selected; a waypoint whose name is already a location
  # is shown disabled and is skipped on import whatever was submitted.
  defp offer_waypoints(socket, attachment, waypoints) do
    assign(socket,
      pending_waypoints: %{
        attachment_id: attachment.id,
        filename: attachment.filename,
        waypoints: waypoints,
        radius: "500"
      },
      selected_waypoints: MapSet.new(0..(length(waypoints) - 1)//1)
    )
  end

  defp forget_waypoints_of(
         %{assigns: %{pending_waypoints: %{attachment_id: id}}} = socket,
         %{id: id}
       ),
       do: assign(socket, pending_waypoints: nil, selected_waypoints: MapSet.new())

  defp forget_waypoints_of(socket, _attachment), do: socket

  # The checkbox values are positions in the offered list; anything else in
  # the params (the hidden blank, a forged value) is ignored.
  defp chosen_waypoints(params) do
    params
    |> Map.get("waypoints", [])
    |> List.wrap()
    |> Enum.flat_map(fn value ->
      case is_binary(value) && Integer.parse(value) do
        {index, ""} when index >= 0 -> [index]
        _not_an_index -> []
      end
    end)
    |> MapSet.new()
  end

  defp location_name_taken?(operation, waypoint),
    do: Enum.any?(operation.locations, &(&1.name == waypoint.name))

  defp gpx_read_message(attachment, [], []),
    do: "#{attachment.filename} has no routes or waypoints in it."

  defp gpx_read_message(attachment, routes, waypoints) do
    "Read #{attachment.filename}: #{count(routes, "route")} drawn on the map, " <>
      "#{count(waypoints, "waypoint")} found."
  end

  defp waypoints_added_message(added, 0), do: "Added #{count(added, "location")}."

  defp waypoints_added_message(added, skipped),
    do: "Added #{count(added, "location")}; skipped #{skipped} whose name is already in use."

  defp count(items, noun) when is_list(items), do: count(length(items), noun)
  defp count(1, noun), do: "1 #{noun}"
  defp count(number, noun), do: "#{number} #{noun}s"

  defp route_filename(operation, route) do
    case Enum.find(operation.attachments, &(&1.id == route.attachment_id)) do
      nil -> nil
      attachment -> "from #{attachment.filename}"
    end
  end

  defp delete_attachment_confirmation(attachment) do
    if Operations.gpx_attachment?(attachment),
      do: "Delete this attachment and the routes drawn from it?",
      else: "Delete this attachment?"
  end

  # Browsers report no type for extensions they do not know, `.gpx` among
  # them; the bucket and the attachment record both need one.
  defp content_type(filename, type) when type in [nil, ""] do
    if McEmcomm.Gpx.gpx_filename?(filename),
      do: "application/gpx+xml",
      else: "application/octet-stream"
  end

  defp content_type(_filename, type), do: type

  defp presign_entry(entry, socket) do
    key = Storage.build_key("operation-attachments", entry.client_name)
    presigned = Storage.presign_upload(key, content_type(entry.client_name, entry.client_type))
    meta = %{uploader: "S3", key: key, url: presigned.url, fields: presigned.fields}
    {:ok, meta, socket}
  end

  defp markers_json(operation) do
    operation.locations
    |> Enum.map(&%{point: &1.point, title: &1.name, radius_m: &1.geofence_radius_m})
    |> MapHelpers.markers_json()
  end

  defp tactical_form do
    to_form(Operations.change_tactical_call_sign(%OperationTacticalCallSign{}))
  end

  defp pending_point({lat, lng}), do: MapHelpers.point(lat, lng)
  defp pending_point(nil), do: nil
end
