defmodule McEmcommWeb.OperationLive.Show do
  use McEmcommWeb, :live_view

  alias McEmcomm.Accounts.Scope
  alias McEmcomm.Members
  alias McEmcomm.Net
  alias McEmcomm.Operations
  alias McEmcomm.Operations.OperationRsvp
  alias McEmcomm.Storage
  alias McEmcommWeb.ActiveNet
  alias McEmcommWeb.MapHelpers
  alias McEmcommWeb.MemberHelpers
  alias McEmcommWeb.ParamHelpers

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    operation = Operations.get_operation!(id)
    member = socket.assigns.current_scope.member
    admin? = Scope.admin?(socket.assigns.current_scope)

    {:ok,
     socket
     |> assign(
       page_title: operation.title,
       operation: operation,
       member: member,
       admin?: admin?,
       members: if(admin?, do: Members.list_members(status: :approved), else: []),
       markers_json: markers_json(operation),
       routes_json: MapHelpers.routes_json(operation.routes),
       tile_url: MapHelpers.tile_url(),
       nets: [],
       tactical_call_signs: tactical_call_signs(operation),
       nearest_location_id: nil,
       nearest: nil
     )
     |> ActiveNet.attach_before(:operation_nets, &handle_nets_changed/2)
     |> assign_nets()
     |> assign_rsvps()}
  end

  # "Nearest stations" (§32) ranks the stations on the nets on the air for
  # this operation, or members by home location when there is none. A net
  # starting, ending, or being assigned can change which nets those are; the
  # per-net topics carry the check-ins.
  defp handle_nets_changed({:nets_changed, reason}, socket)
       when reason in [:session_started, :session_ended, :operation] do
    {:cont, assign_nets(socket)}
  end

  defp handle_nets_changed(_message, socket), do: {:cont, socket}

  defp assign_nets(socket) do
    was = Enum.map(socket.assigns.nets, & &1.id)
    nets = Net.list_active_sessions_for_operation(socket.assigns.operation.id)
    now = Enum.map(nets, & &1.id)

    # Most `{:nets_changed, _}` messages are about other operations' nets.
    if now == was do
      socket
    else
      if connected?(socket) do
        Enum.each(was -- now, &Net.unsubscribe/1)
        Enum.each(now -- was, &Net.subscribe/1)
      end

      socket |> assign(nets: nets) |> assign_nearest()
    end
  end

  defp assign_nearest(socket) do
    %{operation: operation, nets: nets, nearest_location_id: id} = socket.assigns

    case Enum.find(operation.locations, &(&1.id == id)) do
      nil ->
        assign(socket, nearest: nil, nearest_location_id: nil)

      location ->
        nearest = Net.nearest_for_operation(nets, location.point)
        assign(socket, nearest: Map.put(nearest, :name, location.name))
    end
  end

  @response_labels [yes: "Going", maybe: "Maybe", no: "Not going"]
  @response_options Enum.map(@response_labels, fn {value, label} -> {label, value} end)

  defp assign_rsvps(socket) do
    operation = socket.assigns.operation
    member = socket.assigns.member
    rsvps = Operations.list_rsvps(operation.id)
    own = member && Enum.find(rsvps, &(&1.member_id == member.id))

    assign(socket,
      rsvps: rsvps,
      rsvp_counts: Operations.rsvp_counts(rsvps),
      own_rsvp: own,
      rsvp_open?: not Operations.ended?(operation),
      rsvp_form: to_form(Operations.change_rsvp(own || %OperationRsvp{}))
    )
  end

  defp response_label(response), do: Keyword.fetch!(@response_labels, response)

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active_net={@active_net}>
      <.header>
        {@operation.title}
        <:subtitle>
          {Calendar.strftime(@operation.starts_at, "%B %d, %Y %I:%M %p")} &ndash; {Calendar.strftime(
            @operation.ends_at,
            "%I:%M %p"
          )}
          <span class="badge badge-sm badge-ghost ml-2">{@operation.visibility}</span>
        </:subtitle>
        <:actions>
          <.link
            :if={@admin?}
            id="admin-view-link"
            navigate={~p"/admin/operations/#{@operation.id}/edit"}
            class="btn btn-outline btn-sm"
          >
            Admin View
          </.link>
          <.link
            :if={@operation.radio_plan}
            id="radio-plan-link"
            navigate={~p"/app/operations/#{@operation.id}/ics-205"}
            class="btn btn-outline btn-sm"
          >
            ICS 205
          </.link>
          <.button
            :if={@member && @member.status == :approved && Operations.started?(@operation)}
            phx-click="mark_attendance"
            class="btn btn-primary"
          >
            Mark my attendance
          </.button>
        </:actions>
      </.header>

      <p :if={@operation.description}>{@operation.description}</p>

      <h2 class="text-lg font-semibold mt-6">Locations</h2>
      <.static_map
        :if={@operation.locations != [] or @operation.routes != []}
        id="operation-map"
        label={"Map of #{@operation.title} locations and routes"}
        markers_json={@markers_json}
        routes_json={@routes_json}
        tile_url={@tile_url}
      />
      <ul id="operation-locations" class="mt-2 space-y-1">
        <li :for={loc <- @operation.locations} id={"operation-location-#{loc.id}"} class="text-sm">
          <strong>{loc.name}</strong>
          &middot; geofence {loc.geofence_radius_m}m
          <span :if={loc.notes} class="text-base-content/60"> &mdash; {loc.notes}</span>
          <button
            id={"nearest-location-#{loc.id}"}
            type="button"
            phx-click="nearest"
            phx-value-id={loc.id}
            class="btn btn-ghost btn-xs ml-1"
            aria-expanded={to_string(@nearest_location_id == loc.id)}
            aria-controls="nearest-results"
            aria-label={"Nearest stations to #{loc.name}"}
          >
            Nearest stations
          </button>
        </li>
      </ul>
      <div :if={@operation.locations != []} id="nearest-to">
        <.nearest_stations nearest={@nearest} tactical_call_signs={@tactical_call_signs} />
        <p :if={@nearest && @nets != []} id="nearest-nets" class="text-sm text-base-content/60 mt-1">
          From
          <span :for={{net, index} <- Enum.with_index(@nets)}>
            <span :if={index > 0}>, </span><.link
              navigate={~p"/app/net/#{net.id}"}
              class="link link-hover"
            >{net.name}</.link>
          </span>
          &middot; updates as stations check in and move.
        </p>
      </div>
      <p :if={@operation.locations == []} id="operation-locations-empty" class="text-base-content/60">
        No locations.
      </p>

      <div :if={@operation.routes != []}>
        <h2 class="text-lg font-semibold mt-6">Routes</h2>
        <ul id="operation-routes" class="mt-2 space-y-1">
          <li
            :for={{route, color} <- MapHelpers.colored_routes(@operation.routes)}
            id={"operation-route-#{route.id}"}
            class="text-sm flex items-center gap-2"
          >
            <span
              class="inline-block w-6 h-1 rounded shrink-0"
              style={"background-color: #{color}"}
              aria-hidden="true"
            ></span>
            <strong>{route.name}</strong>
            <span class="text-base-content/60">{MapHelpers.distance_label(route.length_m)}</span>
          </li>
        </ul>
        <p class="text-sm text-base-content/60 mt-1">
          Each route's GPX file is under Attachments.
        </p>
      </div>

      <h2 class="text-lg font-semibold mt-6">Attachments</h2>
      <ul
        :if={@operation.attachments != []}
        class="list bg-base-100 rounded-box border border-base-300"
      >
        <li :for={att <- @operation.attachments} class="list-row items-center">
          <div class="list-col-grow">
            <div class="font-semibold">{att.filename}</div>
            <div class="text-sm text-base-content/60">{att.description}</div>
          </div>
          <button
            type="button"
            class="btn btn-sm btn-outline"
            phx-click="download_attachment"
            phx-value-id={att.id}
            aria-label={"Download #{att.filename}"}
          >
            Download
          </button>
        </li>
      </ul>
      <p :if={@operation.attachments == []} class="text-base-content/60">No attachments.</p>

      <div :if={@operation.tactical_call_signs != []}>
        <h2 class="text-lg font-semibold mt-6">Tactical call signs</h2>
        <p class="text-sm text-base-content/60">
          What each station is called on the net for this operation.
        </p>
        <ul
          id="tactical-call-signs"
          class="list bg-base-100 rounded-box border border-base-300 mt-2"
        >
          <li
            :for={t <- @operation.tactical_call_signs}
            id={"tactical-call-sign-#{t.id}"}
            class="list-row"
          >
            <div class="list-col-grow">
              <strong>{t.tactical_call_sign}</strong>
              &middot; {t.member.name}
              <span :if={t.member.call_sign} class="font-mono text-base-content/60">
                {t.member.call_sign}
              </span>
            </div>
          </li>
        </ul>
      </div>

      <h2 class="text-lg font-semibold mt-6">RSVPs</h2>
      <p id="rsvp-counts" class="text-sm text-base-content/60">
        <span id="rsvp-count-yes">Going: {@rsvp_counts.yes}</span>
        &middot; <span id="rsvp-count-maybe">Maybe: {@rsvp_counts.maybe}</span>
        &middot; <span id="rsvp-count-no">Not going: {@rsvp_counts.no}</span>
      </p>

      <%= cond do %>
        <% @member && @member.status == :approved && @rsvp_open? -> %>
          <.form
            for={@rsvp_form}
            id="rsvp-form"
            phx-submit="rsvp"
            class="mt-2 max-w-md"
            aria-label="Your RSVP"
          >
            <p :if={@own_rsvp} id="rsvp-status" class="text-sm mb-2">
              You replied <strong>{response_label(@own_rsvp.response)}</strong>.
            </p>
            <.input
              field={@rsvp_form[:response]}
              type="select"
              label="Will you be there?"
              options={rsvp_options()}
              prompt="Choose a response"
            />
            <.input
              field={@rsvp_form[:note]}
              type="text"
              label="Note (optional)"
              placeholder="e.g. available after 1400"
              maxlength={OperationRsvp.note_max_length()}
            />
            <.button id="rsvp-submit" class="btn btn-primary btn-sm">
              {if @own_rsvp, do: "Update RSVP", else: "Save RSVP"}
            </.button>
          </.form>
        <% @member && @member.status == :approved -> %>
          <p id="rsvp-closed" class="text-sm text-base-content/60 mt-2">
            RSVPs closed when the operation ended.
          </p>
        <% true -> %>
      <% end %>

      <ul
        :if={@rsvps != []}
        id="rsvps"
        class="list bg-base-100 rounded-box border border-base-300 mt-2"
      >
        <li :for={r <- @rsvps} id={"rsvp-#{r.id}"} class="list-row">
          <div class="list-col-grow">
            {r.member.name} <span :if={r.member.call_sign}>({r.member.call_sign})</span>
            <span class="badge badge-sm badge-ghost ml-2">{response_label(r.response)}</span>
            <span
              :if={@tactical_call_signs[r.member_id]}
              id={"rsvp-tactical-#{r.id}"}
              class="badge badge-sm badge-outline ml-1"
            >
              <span class="sr-only">Tactical call sign</span> {@tactical_call_signs[r.member_id]}
            </span>
            <div :if={r.note} class="text-sm text-base-content/60">{r.note}</div>
          </div>
        </li>
      </ul>
      <p :if={@rsvps == []} id="rsvps-empty" class="text-base-content/60">No RSVPs yet.</p>

      <h2 class="text-lg font-semibold mt-6">Attendance</h2>
      <ul
        :if={@operation.attendance != []}
        class="list bg-base-100 rounded-box border border-base-300"
      >
        <li :for={a <- @operation.attendance} id={"attendance-#{a.id}"} class="list-row">
          {a.member.name} <span :if={a.member.call_sign}>({a.member.call_sign})</span>
          <span class="badge badge-sm badge-ghost ml-2">{a.source}</span>
        </li>
      </ul>
      <p :if={@operation.attendance == []} class="text-base-content/60">
        No recorded attendance yet.
      </p>
      <.form
        :if={@admin? && Operations.started?(@operation)}
        for={%{}}
        id="attendance-form"
        phx-submit="record_attendance"
        class="flex flex-wrap gap-2 items-end mt-2"
        aria-label="Record a member's attendance"
      >
        <.input
          type="select"
          id="attendance-member"
          name="member_id"
          value={nil}
          label="Member who attended"
          prompt="Choose a member"
          options={MemberHelpers.options(unrecorded(@members, @operation))}
          required
        />
        <.button class="btn btn-secondary mb-3">Record attendance</.button>
      </.form>

      <.link navigate={~p"/app/operations"} class="link mt-4 inline-block">&larr; Back to operations</.link>
    </Layouts.app>
    """
  end

  @impl true
  def handle_event("rsvp", %{"operation_rsvp" => params}, socket) do
    case Operations.rsvp(socket.assigns.operation, socket.assigns.member.id, params) do
      {:ok, _rsvp} ->
        {:noreply,
         socket
         |> put_flash(:info, "RSVP saved.")
         |> assign_rsvps()}

      # The window moved since the page was opened, so the operation it shows
      # is out of date too.
      {:error, :operation_ended} ->
        {:noreply,
         socket
         |> assign_operation(Operations.get_operation!(socket.assigns.operation.id))
         |> put_flash(:error, "RSVPs closed when the operation ended.")
         |> assign_rsvps()}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, rsvp_form: to_form(changeset))}
    end
  end

  # A second click on the same location closes its list.
  def handle_event("nearest", %{"id" => id}, socket) do
    id = ParamHelpers.id(id)
    id = if id == socket.assigns.nearest_location_id, do: nil, else: id
    {:noreply, socket |> assign(nearest_location_id: id) |> assign_nearest()}
  end

  def handle_event("mark_attendance", _params, socket) do
    member = socket.assigns.member

    {:noreply,
     put_recorded(
       socket,
       Operations.record_attendance(socket.assigns.operation.id, member.id, :manual)
     )}
  end

  # Any member can send this event, so the form being hidden is not the gate.
  def handle_event("record_attendance", params, %{assigns: %{admin?: true}} = socket) do
    %{operation: operation, members: members} = socket.assigns

    case ParamHelpers.known_id(members, params["member_id"]) do
      nil ->
        {:noreply, put_flash(socket, :error, "Choose a member.")}

      member_id ->
        {:noreply,
         put_recorded(socket, Operations.record_attendance(operation.id, member_id, :admin))}
    end
  end

  def handle_event("record_attendance", _params, socket) do
    {:noreply, put_flash(socket, :error, "Only administrators can record another member.")}
  end

  def handle_event("download_attachment", %{"id" => id}, socket) do
    id = ParamHelpers.id(id)

    case Enum.find(socket.assigns.operation.attachments, &(&1.id == id)) do
      nil ->
        {:noreply, put_flash(socket, :error, "That attachment is no longer available.")}

      attachment ->
        {:noreply, redirect(socket, external: Storage.presign_download_url(attachment.key))}
    end
  end

  @impl true
  def handle_info({event, _payload}, socket)
      when event in [:checkin_added, :checkin_updated] do
    {:noreply, assign_nearest(socket)}
  end

  # The nets topic announces a net ending or changing operation too, and
  # that is what refreshes the list of nets; these need no work of their own.
  def handle_info({event, _payload}, socket)
      when event in [:session_ended, :session_updated, :session_renamed] do
    {:noreply, socket}
  end

  defp put_recorded(socket, {:ok, _attendance}) do
    socket
    |> put_flash(:info, "Attendance recorded.")
    |> assign_operation(Operations.get_operation!(socket.assigns.operation.id))
  end

  defp put_recorded(socket, {:error, :not_started}),
    do: put_flash(socket, :error, "That operation hasn't started yet.")

  defp put_recorded(socket, {:error, :not_approved}),
    do: put_flash(socket, :error, "Only an approved member's attendance can be recorded.")

  defp put_recorded(socket, {:error, _changeset}),
    do: put_flash(socket, :error, "Could not record attendance.")

  defp unrecorded(members, operation) do
    recorded = MapSet.new(operation.attendance, & &1.member_id)
    Enum.reject(members, &(&1.id in recorded))
  end

  defp rsvp_options, do: @response_options

  defp assign_operation(socket, operation) do
    assign(socket, operation: operation, tactical_call_signs: tactical_call_signs(operation))
  end

  defp tactical_call_signs(operation) do
    Map.new(operation.tactical_call_signs, &{&1.member_id, &1.tactical_call_sign})
  end

  defp markers_json(operation) do
    operation.locations
    |> Enum.map(&%{point: &1.point, title: &1.name, radius_m: &1.geofence_radius_m})
    |> MapHelpers.markers_json()
  end
end
