defmodule McEmcommWeb.NetLive.Show do
  use McEmcommWeb, :live_view

  alias McEmcomm.Callsigns
  alias McEmcomm.Callsigns.License
  alias McEmcomm.Locations
  alias McEmcomm.Members
  alias McEmcomm.Members.Member
  alias McEmcomm.Net
  alias McEmcomm.Net.NetCheckin
  alias McEmcomm.Operations
  alias McEmcomm.TacticalCallSign
  alias McEmcommWeb.MapHelpers
  alias McEmcommWeb.ParamHelpers

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    session = Net.get_session!(id)

    if connected?(socket), do: Net.subscribe(session.id)

    socket =
      socket
      |> assign(
        page_title: session.name || "Net ##{session.id}",
        session: session,
        editing_name?: false,
        name_form: to_form(%{"name" => session.name}, as: :net_session),
        editing_aprs_keyword?: false,
        aprs_keyword_form: to_form(Net.change_session(session)),
        checkin_form: to_form(Net.change_checkin(%NetCheckin{})),
        editing_checkin: nil,
        edit_checkin_form: nil,
        default_locations: Locations.list_default_locations(),
        operations: assignable_operations(session),
        editing_operation?: false,
        ncs_modal?: false,
        ncs_query: "",
        ncs_results: nil,
        nearest_ref: "",
        nearest_point: nil,
        nearest: nil,
        # What license records say about guests' call signs (§34).
        licenses: %{},
        tile_url: MapHelpers.tile_url()
      )
      |> assign_markers()

    socket =
      if connected?(socket), do: identify_guests(socket, session.checkins), else: socket

    {:ok, socket}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active_net={@active_net}>
      <.header>
        <%= if @editing_name? do %>
          <.form
            for={@name_form}
            id="net-name-form"
            phx-submit="rename_session"
            class="flex flex-wrap gap-2 items-center"
          >
            <.input field={@name_form[:name]} aria-label="Net name" />
            <.button class="btn btn-primary btn-sm">Save</.button>
            <button type="button" phx-click="cancel_edit_name" class="btn btn-ghost btn-sm">
              Cancel
            </button>
          </.form>
        <% else %>
          {@session.name || "Net ##{@session.id}"}
          <button
            id="edit-net-name"
            type="button"
            phx-click="edit_name"
            class="btn btn-ghost btn-xs align-middle"
            title="Edit net name"
            aria-label="Edit net name"
          >
            <.icon name="hero-pencil-square" class="size-4" />
          </button>
        <% end %>
        <:subtitle>Started {Calendar.strftime(@session.started_at, "%Y-%m-%d %H:%M")}</:subtitle>
        <:actions>
          <.button
            :if={is_nil(@session.ended_at)}
            phx-click="end_session"
            class="btn btn-outline btn-sm"
          >
            End net
          </.button>
        </:actions>
      </.header>

      <div id="net-control" class="mt-2 flex flex-wrap items-center gap-2">
        <span class="font-semibold">Net control:</span>
        <span :if={@session.net_control_member}>
          {@session.net_control_member.name}<span :if={@session.net_control_member.call_sign}> &middot; <span class="font-mono">{@session.net_control_member.call_sign}</span></span>
        </span>
        <span :if={is_nil(@session.net_control_member)} class="text-base-content/60 italic">
          Vacant
        </span>
        <%= if is_nil(@session.ended_at) do %>
          <button
            :if={not net_control?(@current_scope, @session)}
            id="take-net-control"
            type="button"
            phx-click="take_net_control"
            class="btn btn-outline btn-xs"
          >
            Take net control
          </button>
          <button
            id="change-net-control"
            type="button"
            phx-click="open_ncs_modal"
            class="btn btn-ghost btn-xs"
            aria-label="Change net control"
          >
            Change
          </button>
          <button
            :if={@session.net_control_member}
            id="vacate-net-control"
            type="button"
            phx-click="vacate_net_control"
            data-confirm="Vacate net control?"
            class="btn btn-ghost btn-xs"
          >
            Vacate
          </button>
        <% end %>
      </div>

      <div id="net-operation" class="mt-1 flex flex-wrap items-center gap-2">
        <%= if @editing_operation? do %>
          <form id="net-operation-form" phx-submit="assign_operation" class="flex gap-2 items-end">
            <.input
              type="select"
              id="net-operation-select"
              name="operation_id"
              value={@session.operation_id}
              label="Operation"
              prompt="No operation"
              options={Enum.map(@operations, &{operation_option_label(&1), &1.id})}
            />
            <.button class="btn btn-primary btn-sm mb-3">Save</.button>
            <button
              type="button"
              phx-click="cancel_edit_operation"
              class="btn btn-ghost btn-sm mb-3"
            >
              Cancel
            </button>
          </form>
        <% else %>
          <span class="font-semibold">Operation:</span>
          <span :if={@session.operation}>
            <.link navigate={~p"/app/operations/#{@session.operation.id}"} class="link link-hover">
              {@session.operation.title}
            </.link>
          </span>
          <span :if={is_nil(@session.operation)} class="text-base-content/60 italic">None</span>
          <button
            :if={is_nil(@session.ended_at)}
            id="edit-net-operation"
            type="button"
            phx-click="edit_operation"
            class="btn btn-ghost btn-xs"
            title="Assign operation"
            aria-label="Assign operation"
          >
            <.icon name="hero-pencil-square" class="size-4" />
          </button>
        <% end %>
      </div>

      <div id="net-aprs-keyword" class="mt-1 flex flex-wrap items-center gap-2">
        <%= if @editing_aprs_keyword? do %>
          <.form
            for={@aprs_keyword_form}
            id="net-aprs-keyword-form"
            phx-submit="update_aprs_keyword"
            class="flex gap-2 items-end"
          >
            <.input
              field={@aprs_keyword_form[:aprs_keyword]}
              id="net-aprs-keyword-input"
              label="APRS keyword"
            />
            <.button class="btn btn-primary btn-sm mb-3">Save</.button>
            <button
              type="button"
              phx-click="cancel_edit_aprs_keyword"
              class="btn btn-ghost btn-sm mb-3"
            >
              Cancel
            </button>
          </.form>
        <% else %>
          <span class="font-semibold">APRS keyword:</span>
          <span class="font-mono">{@session.aprs_keyword}</span>
          <button
            :if={is_nil(@session.ended_at)}
            id="edit-net-aprs-keyword"
            type="button"
            phx-click="edit_aprs_keyword"
            class="btn btn-ghost btn-xs"
            title="Edit APRS keyword"
            aria-label="Edit APRS keyword"
          >
            <.icon name="hero-pencil-square" class="size-4" />
          </button>
          <span class="text-sm text-base-content/60">
            Stations beaconing it in an APRS position comment are checked in here.
          </span>
        <% end %>
      </div>

      <.modal :if={@ncs_modal?} id="ncs-modal" title="Change net control" on_close="close_ncs_modal">
        <form id="ncs-search-form" phx-submit="search_ncs">
          <.input
            name="call_sign"
            value={@ncs_query}
            label="Call sign"
            placeholder="Full or partial call sign, then Enter"
            phx-mounted={JS.focus()}
            autocomplete="off"
          />
        </form>
        <div id="ncs-results-region" aria-live="polite">
          <ul
            :if={@ncs_results}
            id="ncs-results"
            class="menu bg-base-100 rounded-box border border-base-300 mt-2 w-full"
            aria-label="Matching members"
          >
            <li :if={@ncs_results == []} class="menu-title">No members match that call sign.</li>
            <li :for={member <- @ncs_results}>
              <button type="button" phx-click="assign_net_control" phx-value-member-id={member.id}>
                <span class="font-mono">{member.call_sign}</span>
                {member.name}
              </button>
            </li>
          </ul>
        </div>
        <div class="modal-action">
          <button type="button" phx-click="close_ncs_modal" class="btn btn-ghost">Close</button>
        </div>
      </.modal>

      <.form
        :if={is_nil(@session.ended_at)}
        for={@checkin_form}
        id="checkin-form"
        phx-submit="check_in"
        phx-hook=".ResetOnSave"
        class="flex gap-2 items-end flex-wrap mt-4"
      >
        <.input field={@checkin_form[:call_sign]} label="Call sign" required />
        <.input
          field={@checkin_form[:tactical_call_sign]}
          id="checkin-tactical"
          label="Tactical call sign"
          placeholder="Optional, e.g. SAG1"
          maxlength={TacticalCallSign.max_length()}
          autocomplete="off"
        />
        <.input
          type="select"
          id="checkin-location"
          name="location_ref"
          value=""
          label="Location"
          options={location_options(@session, @default_locations)}
        />
        <.input field={@checkin_form[:notes]} label="Notes" />
        <.button class="btn btn-primary mb-3">Check in</.button>
      </.form>
      <script :type={Phoenix.LiveView.ColocatedHook} name=".ResetOnSave">
        export default {
          mounted() {
            this.handleEvent("checkin_saved", () => {
              this.el.reset()
              const callSign = this.el.elements["net_checkin[call_sign]"]
              if (!callSign) return
              // LiveView refocuses the submit button after the ack, at an
              // unpredictable point after this event; redirect that focus to
              // the call sign field for a short window.
              const redirect = (e) => { if (e.target !== callSign) callSign.focus() }
              this.el.addEventListener("focusin", redirect)
              requestAnimationFrame(() => callSign.focus())
              setTimeout(() => this.el.removeEventListener("focusin", redirect), 300)
            })
          }
        }
      </script>

      <h2 class="text-lg font-semibold mt-8">Roster</h2>

      <.modal
        :if={@editing_checkin}
        id="edit-checkin-modal"
        title="Edit check-in"
        on_close="cancel_edit_checkin"
      >
        <.form for={@edit_checkin_form} id="edit-checkin-form" phx-submit="update_checkin">
          <.input
            field={@edit_checkin_form[:call_sign]}
            id="edit-checkin-call-sign"
            label="Call sign"
            required
          />
          <.input
            field={@edit_checkin_form[:tactical_call_sign]}
            id="edit-checkin-tactical"
            label="Tactical call sign"
            placeholder="Leave blank for none"
            maxlength={TacticalCallSign.max_length()}
            autocomplete="off"
          />
          <.input
            type="select"
            id="edit-checkin-location"
            name="location_ref"
            value=""
            label="Location"
            options={edit_location_options(@session, @default_locations, @editing_checkin)}
          />
          <.input field={@edit_checkin_form[:notes]} id="edit-checkin-notes" label="Notes" />
          <div class="modal-action">
            <button type="button" phx-click="cancel_edit_checkin" class="btn btn-ghost">
              Cancel
            </button>
            <.button class="btn btn-primary">Save</.button>
          </div>
        </.form>
      </.modal>

      <.table id="checkins" rows={@session.checkins} row_id={&"checkin-row-#{&1.id}"}>
        <:col :let={c} label="Station">
          <span
            :if={c.tactical_call_sign}
            id={"checkin-tactical-#{c.id}"}
            class="font-semibold mr-1"
          >
            {c.tactical_call_sign}
          </span>
          <span class={["font-mono", c.tactical_call_sign && "text-base-content/60"]}>
            {c.call_sign}
          </span>
          <.guest_license :if={is_nil(@session.ended_at)} checkin={c} licenses={@licenses} />
          <span
            :if={c.aprs_call_sign}
            id={"checkin-aprs-#{c.id}"}
            class="badge badge-outline badge-xs ml-1"
            title="Position via APRS-IS"
          >
            <span class="sr-only">Position via</span> APRS · {c.aprs_call_sign}
          </span>
        </:col>
        <:col :let={c} label="Member">{c.member && c.member.name}</:col>
        <:col :let={c} label="Location">{c.location_name}</:col>
        <:col :let={c} label="Notes">{c.notes}</:col>
        <:col :let={c} label="Joined">{Calendar.strftime(c.recorded_at, "%H:%M:%S")}</:col>
        <:col :let={c} label="Left">
          {c.ended_at && Calendar.strftime(c.ended_at, "%H:%M:%S")}
        </:col>
        <:col :let={c} label="Duration">{format_duration(c)}</:col>
        <:action :let={c}>
          <button
            id={"edit-checkin-#{c.id}"}
            type="button"
            phx-click="edit_checkin"
            phx-value-id={c.id}
            class="btn btn-ghost btn-xs"
            title="Edit check-in"
            aria-label={"Edit check-in for #{station_label(c)}"}
          >
            <.icon name="hero-pencil-square" class="size-4" />
          </button>
          <button
            :if={is_nil(c.ended_at) and is_nil(@session.ended_at)}
            id={"checkout-checkin-#{c.id}"}
            type="button"
            phx-click="check_out"
            phx-value-id={c.id}
            class="btn btn-ghost btn-xs"
            title="Log leaving the net"
            aria-label={"Log #{station_label(c)} leaving the net"}
          >
            Leave
          </button>
        </:action>
      </.table>

      <section :if={is_nil(@session.ended_at)} id="nearest-to" aria-labelledby="nearest-to-heading">
        <h2 id="nearest-to-heading" class="text-lg font-semibold mt-8">Nearest to</h2>
        <p class="text-sm text-base-content/60">
          Choose a place to rank the stations on the net by how close they are to it.
        </p>
        <form id="nearest-form" phx-change="nearest_target" phx-submit="nearest_target" class="mt-2">
          <.input
            type="select"
            id="nearest-target"
            name="target"
            value={@nearest_ref}
            label="Place"
            prompt="Choose a place"
            options={nearest_options(@session, @default_locations)}
          />
        </form>
        <div :if={@nearest_ref == "point"} id="nearest-point">
          <.map_picker
            id="nearest-map"
            label="Map for choosing the place to measure from"
            point={@nearest_point}
            tile_url={@tile_url}
            on_submit="nearest_set_point"
          />
        </div>
        <.nearest_stations nearest={@nearest} />
      </section>

      <h2 class="text-lg font-semibold mt-8">On-net map</h2>
      <p class="text-sm text-base-content/60">
        <%= if is_nil(@session.ended_at) do %>
          Operators currently on the net with a known location.
        <% else %>
          Everyone who checked in with a known location.
        <% end %>
      </p>
      <.static_map
        id="net-map"
        label="Map of stations on the net"
        markers_json={@net_markers_json}
        tile_url={@tile_url}
      />
    </Layouts.app>
    """
  end

  attr :checkin, NetCheckin, required: true
  attr :licenses, :map, required: true

  # Who a guest's call sign is licensed to (§34). A member is already named in
  # the Member column.
  defp guest_license(assigns) do
    answer =
      if is_nil(assigns.checkin.member_id),
        do: assigns.licenses[Callsigns.normalize(assigns.checkin.call_sign)]

    assigns = assign(assigns, answer: answer)

    ~H"""
    <span
      :if={@answer && @answer != :loading}
      id={"checkin-license-#{@checkin.id}"}
      class="block text-sm text-base-content/60"
    >
      <%= case @answer do %>
        <% {:ok, license} -> %>
          {license.name || "Licensed"}
          <span :if={License.expired?(license)} class="badge badge-warning badge-xs">
            License expired {license.expires_on}
          </span>
        <% :not_found -> %>
          Not in license records
        <% :unavailable -> %>
          License not checked
      <% end %>
    </span>
    """
  end

  # Looks up the guests among `checkins` without holding the page up. A call
  # sign that could not be checked is tried again when its check-in changes.
  # An ended net is a log: nothing on it is looked up.
  defp identify_guests(%{assigns: %{session: %{ended_at: nil}}} = socket, checkins) do
    checkins
    |> Enum.filter(&is_nil(&1.member_id))
    |> Enum.map(&Callsigns.normalize(&1.call_sign))
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.filter(&(socket.assigns.licenses[&1] in [nil, :unavailable]))
    |> Enum.reduce(socket, fn call_sign, socket ->
      socket
      |> assign(licenses: Map.put(socket.assigns.licenses, call_sign, :loading))
      |> start_async({:license, call_sign}, fn -> Callsigns.identify(call_sign) end)
    end)
  end

  defp identify_guests(socket, _checkins), do: socket

  @impl true
  def handle_async({:license, call_sign}, result, socket) do
    answer =
      case result do
        {:ok, answer} -> answer
        {:exit, _reason} -> :unavailable
      end

    {:noreply, assign(socket, licenses: Map.put(socket.assigns.licenses, call_sign, answer))}
  end

  @impl true
  def handle_event("check_in", %{"net_checkin" => params} = event_params, socket) do
    params = Map.put(params, "location_ref", event_params["location_ref"])

    case Net.check_in(socket.assigns.session, params) do
      {:ok, _checkin} ->
        {:noreply,
         socket
         |> assign(checkin_form: to_form(Net.change_checkin(%NetCheckin{})))
         |> push_event("checkin_saved", %{})}

      {:error, :ended} ->
        net_has_ended(socket)

      {:error, changeset} ->
        {:noreply, assign(socket, checkin_form: to_form(changeset))}
    end
  end

  def handle_event("edit_name", _params, socket) do
    {:noreply,
     assign(socket,
       editing_name?: true,
       name_form: to_form(%{"name" => socket.assigns.session.name}, as: :net_session)
     )}
  end

  def handle_event("cancel_edit_name", _params, socket) do
    {:noreply, assign(socket, editing_name?: false)}
  end

  def handle_event("rename_session", %{"net_session" => %{"name" => name}}, socket) do
    case Net.rename_session(socket.assigns.session, name) do
      {:ok, session} ->
        {:noreply,
         assign(socket,
           session: %{socket.assigns.session | name: session.name},
           page_title: session.name,
           editing_name?: false
         )}

      {:error, _changeset} ->
        {:noreply, put_flash(socket, :error, "Net name can't be blank.")}
    end
  end

  def handle_event("edit_aprs_keyword", _params, socket) do
    {:noreply,
     assign(socket,
       editing_aprs_keyword?: true,
       aprs_keyword_form: to_form(Net.change_session(socket.assigns.session))
     )}
  end

  def handle_event("cancel_edit_aprs_keyword", _params, socket) do
    {:noreply, assign(socket, editing_aprs_keyword?: false)}
  end

  def handle_event(
        "update_aprs_keyword",
        %{"net_session" => %{"aprs_keyword" => keyword}},
        socket
      ) do
    case Net.update_aprs_keyword(socket.assigns.session, keyword) do
      {:ok, session} ->
        {:noreply,
         socket |> assign(session: session, editing_aprs_keyword?: false) |> assign_markers()}

      {:error, :ended} ->
        net_has_ended(socket)

      {:error, changeset} ->
        {:noreply, assign(socket, aprs_keyword_form: to_form(changeset))}
    end
  end

  def handle_event("edit_checkin", %{"id" => id}, socket) do
    case find_checkin(socket, id) do
      nil ->
        {:noreply, socket}

      checkin ->
        {:noreply,
         assign(socket,
           editing_checkin: checkin,
           edit_checkin_form: to_form(Net.change_checkin(checkin))
         )}
    end
  end

  def handle_event("cancel_edit_checkin", _params, socket) do
    {:noreply, assign(socket, editing_checkin: nil, edit_checkin_form: nil)}
  end

  def handle_event("update_checkin", %{"net_checkin" => params} = event_params, socket) do
    params = Map.put(params, "location_ref", event_params["location_ref"])

    case Net.update_checkin(socket.assigns.session, socket.assigns.editing_checkin, params) do
      {:ok, _checkin} ->
        {:noreply, assign(socket, editing_checkin: nil, edit_checkin_form: nil)}

      {:error, changeset} ->
        {:noreply, assign(socket, edit_checkin_form: to_form(changeset))}
    end
  end

  def handle_event("take_net_control", _params, socket) do
    case socket.assigns.current_scope.member do
      %Member{} = member -> assign_net_control(socket, member)
      _ -> {:noreply, put_flash(socket, :error, "Only approved members may take net control.")}
    end
  end

  def handle_event("open_ncs_modal", _params, socket) do
    {:noreply, assign(socket, ncs_modal?: true, ncs_query: "", ncs_results: nil)}
  end

  def handle_event("close_ncs_modal", _params, socket) do
    {:noreply, assign(socket, ncs_modal?: false, ncs_results: nil)}
  end

  def handle_event("search_ncs", %{"call_sign" => query}, socket) do
    {:noreply,
     assign(socket, ncs_results: Members.search_members_by_call_sign(query), ncs_query: query)}
  end

  def handle_event("assign_net_control", %{"member-id" => member_id}, socket) do
    with id when is_integer(id) <- ParamHelpers.id(member_id),
         %Member{} = member <- Members.get_member(id) do
      assign_net_control(socket, member)
    else
      _unknown -> {:noreply, put_flash(socket, :error, "That member could not be found.")}
    end
  end

  def handle_event("vacate_net_control", _params, socket) do
    case Net.vacate_net_control(socket.assigns.session) do
      {:ok, session} -> {:noreply, socket |> assign(session: session) |> assign_markers()}
      {:error, :ended} -> net_has_ended(socket)
    end
  end

  def handle_event("edit_operation", _params, socket) do
    {:noreply, assign(socket, editing_operation?: true)}
  end

  def handle_event("cancel_edit_operation", _params, socket) do
    {:noreply, assign(socket, editing_operation?: false)}
  end

  # A blank choice unassigns; anything else must name an operation, so that a
  # malformed id cannot be mistaken for a blank one.
  def handle_event("assign_operation", %{"operation_id" => ""}, socket) do
    assign_operation(socket, nil)
  end

  def handle_event("assign_operation", %{"operation_id" => param}, socket) do
    case ParamHelpers.id(param) do
      nil -> operation_not_in_progress(socket)
      id -> assign_operation(socket, id)
    end
  end

  def handle_event("nearest_target", %{"target" => ref}, socket) do
    {:noreply, socket |> assign(nearest_ref: ref) |> assign_markers()}
  end

  # The picker is only on the page while "Point on map" is the chosen place.
  def handle_event("point_selected", params, socket) do
    handle_event("nearest_set_point", params, socket)
  end

  def handle_event("nearest_set_point", params, socket) do
    case MapHelpers.parse_coordinates(params) do
      {:ok, point} -> set_nearest_point(socket, point)
      :error -> {:noreply, put_flash(socket, :error, MapHelpers.invalid_coordinates_message())}
    end
  end

  def handle_event("check_out", %{"id" => id}, socket) do
    case find_checkin(socket, id) do
      %NetCheckin{ended_at: nil} = checkin ->
        {:ok, _checkin} = Net.check_out(checkin)
        {:noreply, socket}

      _already_ended ->
        {:noreply, socket}
    end
  end

  def handle_event("end_session", _params, socket) do
    case Net.end_session(socket.assigns.session) do
      # Reload for the ended check-ins; other viewers refresh via :session_ended.
      {:ok, _session} -> {:noreply, reload_ended(socket)}
      {:error, :ended} -> net_has_ended(socket)
    end
  end

  @impl true
  def handle_info({:checkin_added, checkin}, socket) do
    session = socket.assigns.session

    {:noreply,
     socket
     |> assign(session: %{session | checkins: session.checkins ++ [checkin]})
     |> assign_markers()
     |> identify_guests([checkin])}
  end

  def handle_info({:checkin_updated, checkin}, socket) do
    session = socket.assigns.session

    checkins =
      Enum.map(session.checkins, fn c -> if c.id == checkin.id, do: checkin, else: c end)

    {:noreply,
     socket
     |> assign(session: %{session | checkins: checkins})
     |> assign_markers()
     |> identify_guests([checkin])}
  end

  def handle_info({:session_ended, _session}, socket) do
    {:noreply, socket |> assign(editing_checkin: nil, edit_checkin_form: nil) |> reload_ended()}
  end

  def handle_info({:session_updated, session}, socket) do
    {:noreply,
     socket
     |> assign(session: session, editing_operation?: false)
     |> assign_markers()}
  end

  def handle_info({:session_renamed, renamed}, socket) do
    session = socket.assigns.session
    {:noreply, assign(socket, session: %{session | name: renamed.name}, page_title: renamed.name)}
  end

  defp net_control?(%{member: %Member{id: id}}, session) do
    session.net_control_member_id == id
  end

  defp net_control?(_scope, _session), do: false

  defp assign_net_control(socket, member) do
    case Net.assign_net_control(socket.assigns.session, member) do
      {:ok, session} ->
        {:noreply,
         socket
         |> assign(session: session, ncs_modal?: false, ncs_results: nil)
         |> assign_markers()}

      {:error, :ended} ->
        net_has_ended(socket)

      {:error, :not_approved} ->
        {:noreply,
         socket
         |> put_flash(:error, "Only approved members may be net control.")
         |> assign(ncs_modal?: false, ncs_results: nil)}
    end
  end

  defp assign_operation(socket, operation_id) do
    case Net.assign_operation(socket.assigns.session, operation_id) do
      {:ok, session} ->
        {:noreply,
         socket |> assign(session: session, editing_operation?: false) |> assign_markers()}

      {:error, :ended} ->
        net_has_ended(socket)

      {:error, %Ecto.Changeset{}} ->
        operation_not_in_progress(socket)
    end
  end

  defp operation_not_in_progress(socket) do
    {:noreply,
     socket
     |> assign(operations: assignable_operations(socket.assigns.session))
     |> put_flash(:error, "That operation is not in progress.")}
  end

  # Reloads the session and closes the forms an ended net no longer offers.
  defp reload_ended(socket) do
    socket
    |> assign(
      session: Net.get_session!(socket.assigns.session.id),
      editing_aprs_keyword?: false,
      editing_operation?: false,
      ncs_modal?: false,
      ncs_results: nil
    )
    |> assign_markers()
  end

  defp net_has_ended(socket) do
    {:noreply, socket |> reload_ended() |> put_flash(:error, "This net has ended.")}
  end

  defp set_nearest_point(socket, point) do
    {:noreply,
     socket
     |> assign(nearest_ref: "point", nearest_point: point)
     |> assign_markers()
     |> MapHelpers.push_point("nearest-map", point)}
  end

  # The ranking is recomputed with the markers, so it follows every check-in,
  # APRS position, and operation change that reaches this page (§32). A place
  # that no longer resolves (its operation was unassigned) clears the choice.
  defp assign_nearest(socket) do
    %{session: session, nearest_ref: ref, nearest_point: point} = socket.assigns

    target =
      cond do
        not is_nil(session.ended_at) -> :error
        ref == "point" and is_nil(point) -> :pending
        ref == "point" -> {:ok, %{name: "the map point", point: point}}
        true -> Net.nearest_target(session, ref)
      end

    case target do
      {:ok, %{name: name, point: point}} ->
        nearest = session |> Net.nearest_stations(point) |> Map.merge(%{name: name, point: point})
        assign(socket, nearest: nearest)

      :pending ->
        assign(socket, nearest: nil)

      :error ->
        assign(socket, nearest: nil, nearest_ref: "")
    end
  end

  defp nearest_options(session, default_locations) do
    operation_location_options(session) ++
      default_location_options(default_locations) ++ [{"Point on map…", "point"}]
  end

  defp nearest_marker(%{nearest: %{name: name, point: point}}),
    do: [%{point: point, title: "Nearest to: #{name}"}]

  defp nearest_marker(_assigns), do: []

  # While the net is live the map tracks who is on frequency right now; once
  # it ends, the map becomes the record of everyone who checked in.
  defp assign_markers(socket) do
    socket = assign_nearest(socket)
    session = socket.assigns.session

    checkins =
      if is_nil(session.ended_at) do
        Enum.filter(session.checkins, &is_nil(&1.ended_at))
      else
        session.checkins
      end

    markers =
      checkins
      |> Enum.uniq_by(&{&1.call_sign, &1.location_point && &1.location_point.coordinates})
      |> Enum.map(fn c -> %{point: c.location_point, title: marker_title(c)} end)

    assign(socket,
      net_markers_json: MapHelpers.markers_json(markers ++ nearest_marker(socket.assigns))
    )
  end

  defp marker_title(checkin) do
    case checkin.location_name do
      nil -> station_label(checkin)
      name -> "#{station_label(checkin)} — #{name}"
    end
  end

  # The tactical call sign leads wherever a station is named (§33).
  defp station_label(%NetCheckin{tactical_call_sign: nil} = checkin), do: checkin.call_sign

  defp station_label(%NetCheckin{} = checkin),
    do: "#{checkin.tactical_call_sign} (#{checkin.call_sign})"

  defp location_options(session, default_locations) do
    [{"QTH (member profile)", ""}] ++
      default_location_options(default_locations) ++ operation_location_options(session)
  end

  defp edit_location_options(session, default_locations, checkin) do
    [
      {"Keep current (#{checkin.location_name || "none"})", ""},
      {"QTH (member profile)", "qth"},
      {"None", "none"}
    ] ++
      default_location_options(default_locations) ++ operation_location_options(session)
  end

  defp default_location_options(default_locations) do
    Enum.map(default_locations, &{&1.name, "default:#{&1.id}"})
  end

  defp operation_location_options(%{operation: %{locations: locations} = operation}) do
    Enum.map(locations, &{"#{operation.title}: #{&1.name}", "op:#{&1.id}"})
  end

  defp operation_location_options(_session), do: []

  # Only an operation that is in progress may be assigned (§14); the current
  # assignment stays selectable so the form can be resubmitted unchanged.
  defp assignable_operations(session) do
    active = Operations.list_operations(active_at: DateTime.utc_now())

    case session.operation do
      %{id: id} = current ->
        if Enum.any?(active, &(&1.id == id)), do: active, else: [current | active]

      nil ->
        active
    end
  end

  defp operation_option_label(operation) do
    "#{operation.title} — #{Calendar.strftime(operation.starts_at, "%Y-%m-%d")}"
  end

  # nil for an id that is malformed or not on this net's roster.
  defp find_checkin(socket, param) do
    id = ParamHelpers.id(param)
    Enum.find(socket.assigns.session.checkins, fn c -> c.id == id end)
  end

  defp format_duration(checkin) do
    case NetCheckin.duration_seconds(checkin) do
      nil -> "—"
      seconds -> format_seconds(seconds)
    end
  end

  defp format_seconds(seconds) when seconds >= 3600 do
    "#{div(seconds, 3600)}h #{seconds |> rem(3600) |> div(60)}m"
  end

  defp format_seconds(seconds), do: "#{div(seconds, 60)}m #{rem(seconds, 60)}s"
end
