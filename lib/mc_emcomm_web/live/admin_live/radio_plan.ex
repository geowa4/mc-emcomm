defmodule McEmcommWeb.AdminLive.RadioPlan do
  @moduledoc """
  Builds an operation's ICS 205 (§35). Adding, moving, and removing a channel
  and leaving one of its fields save at once; the details above the channels
  have a Save button, and what is typed there survives the other changes.
  Opening the page saves nothing.
  """

  use McEmcommWeb, :live_view

  import McEmcommWeb.FrequencyComponents

  alias McEmcomm.Frequencies
  alias McEmcomm.Frequencies.Band
  alias McEmcomm.Frequencies.Frequency
  alias McEmcomm.Operations
  alias McEmcommWeb.ClientTime
  alias McEmcommWeb.ParamHelpers

  @functions ~w(Command Tactical Support Dispatch Logistics)

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    operation = Operations.get_operation!(id)
    defaults = defaults(socket)

    # A saved plan shows what was saved, blanks included.
    details =
      case operation.radio_plan do
        nil -> Operations.change_radio_plan(Operations.new_radio_plan(operation), defaults)
        plan -> Operations.change_radio_plan(plan)
      end

    {:ok,
     socket
     |> assign(
       page_title: "ICS 205: #{operation.title}",
       operation: operation,
       defaults: defaults,
       details_form: to_form(details),
       functions: @functions,
       frequencies: Frequencies.list_frequencies(),
       bands: Band.keys(),
       selected: MapSet.new(),
       status: nil
     )
     |> assign_plan()}
  end

  defp defaults(socket) do
    %{
      "prepared_at" => socket |> ClientTime.tz_offset() |> ClientTime.now(),
      "prepared_by" => preparer(socket.assigns.current_scope)
    }
  end

  defp preparer(%{member: %{name: name, call_sign: call_sign}}) do
    [name, call_sign] |> Enum.reject(&is_nil/1) |> Enum.join(", ") |> String.slice(0, 100)
  end

  defp preparer(_scope), do: nil

  defp assign_plan(socket) do
    plan = Operations.get_radio_plan(socket.assigns.operation.id)
    channels = if plan, do: plan.channels, else: []

    assign(socket,
      plan: plan,
      channels: channels,
      channel_forms: Map.new(channels, &{&1.id, channel_form(&1)}),
      on_plan: MapSet.new(channels, & &1.frequency_id)
    )
  end

  defp channel_form(%{id: id} = channel),
    do: channel |> Operations.change_radio_plan_channel() |> channel_form(id)

  defp channel_form(changeset, id), do: to_form(changeset, as: :channel, id: "channel-#{id}")

  @impl true
  def render(assigns) do
    assigns = assign(assigns, shown: in_bands(assigns.frequencies, assigns.bands))

    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active_net={@active_net}>
      <.header>
        Radio plan (ICS 205)
        <:subtitle>{@operation.title}</:subtitle>
        <:actions>
          <.link
            :if={@plan}
            id="view-radio-plan"
            navigate={~p"/app/operations/#{@operation.id}/ics-205"}
            class="btn btn-primary"
          >
            View and print
          </.link>
        </:actions>
      </.header>

      <section aria-labelledby="radio-plan-details-heading">
        <h2 id="radio-plan-details-heading" class="text-lg font-semibold">Details</h2>
        <.form
          for={@details_form}
          id="radio-plan-form"
          phx-change="validate_details"
          phx-submit="save_details"
          class="mt-2"
        >
          <div class="grid gap-x-4 sm:grid-cols-2">
            <.input
              field={@details_form[:period_from]}
              type="datetime-local"
              label="Operational period from"
              required
            />
            <.input
              field={@details_form[:period_to]}
              type="datetime-local"
              label="Operational period to"
              required
            />
            <.input
              field={@details_form[:prepared_at]}
              type="datetime-local"
              label="Date and time prepared"
            />
            <.input field={@details_form[:prepared_by]} label="Prepared by" />
          </div>
          <.input
            field={@details_form[:special_instructions]}
            type="textarea"
            label="Special instructions"
            rows="4"
          />
          <.button id="save-radio-plan" class="btn btn-primary">Save details</.button>
        </.form>
      </section>

      <section aria-labelledby="radio-plan-channels-heading" class="mt-8">
        <h2 id="radio-plan-channels-heading" class="text-lg font-semibold">Channels on the plan</h2>
        <p class="text-sm text-base-content/60">
          Each field saves when you leave it. A channel keeps the frequency it was added with; to
          pick up a later correction, remove it and add it again.
        </p>
        <p id="radio-plan-status" role="status" class="my-1 min-h-5 text-sm">{@status}</p>
        <p :if={@channels == []} id="radio-plan-channels-empty" class="text-base-content/60">
          No channels yet. Choose them from the list below.
        </p>
        <ol id="radio-plan-channels" phx-hook=".MoveFocus" class="space-y-3">
          <li
            :for={{channel, index} <- Enum.with_index(@channels)}
            id={"radio-plan-channel-#{channel.id}"}
            class="rounded-box border border-base-300 p-3"
          >
            <div class="flex flex-wrap items-start justify-between gap-2">
              <div>
                <h3 class="font-semibold">{channel.channel_name}</h3>
                <div class="flex flex-wrap gap-x-4 text-sm">
                  <.tuning
                    label="RX"
                    frequency={channel.rx_frequency}
                    width={channel.rx_width}
                    tone={channel.rx_tone}
                  />
                  <.tuning
                    label="TX"
                    frequency={channel.tx_frequency}
                    width={channel.tx_width}
                    tone={channel.tx_tone}
                  />
                </div>
              </div>
              <div class="whitespace-nowrap">
                <button
                  id={"move-channel-up-#{channel.id}"}
                  type="button"
                  class="btn btn-ghost btn-xs"
                  phx-click="move_channel"
                  phx-value-id={channel.id}
                  phx-value-dir="up"
                  disabled={index == 0}
                  aria-label={"Move #{channel.channel_name} up"}
                >
                  <.icon name="hero-chevron-up" class="size-4" />
                </button>
                <button
                  id={"move-channel-down-#{channel.id}"}
                  type="button"
                  class="btn btn-ghost btn-xs"
                  phx-click="move_channel"
                  phx-value-id={channel.id}
                  phx-value-dir="down"
                  disabled={index == length(@channels) - 1}
                  aria-label={"Move #{channel.channel_name} down"}
                >
                  <.icon name="hero-chevron-down" class="size-4" />
                </button>
                <button
                  id={"remove-channel-#{channel.id}"}
                  type="button"
                  class="btn btn-ghost btn-xs"
                  phx-click="remove_channel"
                  phx-value-id={channel.id}
                  data-confirm="Remove this channel from the plan?"
                  aria-label={"Remove #{channel.channel_name}"}
                >
                  Remove
                </button>
              </div>
            </div>
            <.form
              :let={f}
              for={@channel_forms[channel.id]}
              id={"radio-plan-channel-form-#{channel.id}"}
              phx-change="save_channel"
              phx-submit="save_channel"
              class="mt-2 grid gap-x-3 sm:grid-cols-6"
              aria-label={"#{channel.channel_name} on this operation"}
            >
              <input type="hidden" name="channel_id" value={channel.id} />
              <.input field={f[:zone_group]} label="Zone group" phx-debounce="blur" />
              <.input field={f[:channel_number]} label="Ch #" phx-debounce="blur" />
              <div class="sm:col-span-2">
                <.input
                  field={f[:function]}
                  label="Function"
                  list="radio-plan-functions"
                  phx-debounce="blur"
                />
              </div>
              <div class="sm:col-span-2">
                <.input field={f[:assignment]} label="Assignment" phx-debounce="blur" />
              </div>
              <div class="sm:col-span-6">
                <.input
                  field={f[:remarks]}
                  label="Remarks"
                  maxlength={Frequency.remarks_max_length()}
                  phx-debounce="blur"
                />
              </div>
            </.form>
          </li>
        </ol>
        <datalist id="radio-plan-functions">
          <option :for={function <- @functions} value={function}></option>
        </datalist>
      </section>

      <section aria-labelledby="radio-plan-picker-heading" class="mt-8">
        <h2 id="radio-plan-picker-heading" class="text-lg font-semibold">Add channels</h2>
        <p :if={@frequencies == []} id="radio-plan-no-frequencies">
          There are no frequencies to choose from. <.link
            navigate={~p"/admin/frequencies"}
            class="link"
          >Add some to the frequency list</.link>.
        </p>
        <div :if={@frequencies != []}>
          <.band_filter id="picker-bands" selected={@bands} frequencies={@frequencies} />

          <form
            id="radio-plan-picker"
            phx-change="select_frequencies"
            phx-submit="add_channels"
            aria-labelledby="radio-plan-picker-heading"
            class="mt-4"
          >
            <div class="flex flex-wrap items-center gap-2">
              <button
                id="picker-select-all"
                type="button"
                class="btn btn-sm btn-outline"
                phx-click="select_shown"
              >
                Select all shown
              </button>
              <button
                id="picker-select-none"
                type="button"
                class="btn btn-sm btn-outline"
                phx-click="select_none"
              >
                Clear selection
              </button>
              <.button
                id="add-channels"
                class="btn btn-sm btn-primary"
                disabled={MapSet.size(@selected) == 0}
              >
                Add {MapSet.size(@selected)} selected
              </.button>
            </div>
            <input type="hidden" name="frequencies[]" value="" />
            <ul id="picker-frequencies" class="mt-2 divide-y divide-base-300">
              <li :for={f <- @shown} class="py-2">
                <label for={"pick-#{f.id}"} class="flex items-start gap-3">
                  <input
                    type="checkbox"
                    id={"pick-#{f.id}"}
                    name="frequencies[]"
                    value={f.id}
                    checked={f.id in @selected}
                    disabled={f.id in @on_plan}
                    class="checkbox checkbox-sm mt-1"
                  />
                  <span>
                    <span class="font-semibold">{f.channel_name}</span>
                    <span class="text-sm text-base-content/60">{Band.label(f.band)}</span>
                    <span :if={f.id in @on_plan} class="badge badge-sm badge-ghost">On the plan</span>
                    <span class="block text-sm">
                      <span class="font-mono">{mhz(f.rx_frequency, f.rx_width)}</span>
                      <span :if={f.remarks} class="text-base-content/60">{f.remarks}</span>
                    </span>
                  </span>
                </label>
              </li>
              <li :if={@shown == []} id="picker-empty" class="py-2 text-base-content/60">
                No frequencies in the selected bands.
              </li>
            </ul>
          </form>
        </div>
      </section>

      <.link
        id="radio-plan-back"
        navigate={~p"/admin/operations/#{@operation.id}/edit"}
        class="link mt-4 inline-block"
      >
        &larr; Back to the operation
      </.link>

      <script :type={Phoenix.LiveView.ColocatedHook} name=".MoveFocus">
        // Moving a channel moves its row in the page, which drops the focus.
        // Put it back on the button pressed, or on the row's other arrow when
        // the channel reached the end of the list.
        export default {
          beforeUpdate() {
            const button = document.activeElement
            this.focused =
              this.el.contains(button) && button.matches("button[phx-click='move_channel']")
                ? button.id
                : null
          },
          updated() {
            const button = this.focused && document.getElementById(this.focused)
            if (!button) return
            const target = button.disabled
              ? button.closest("li").querySelector("button[phx-click='move_channel']:not(:disabled)")
              : button
            if (target && target !== document.activeElement) target.focus()
          },
        }
      </script>
    </Layouts.app>
    """
  end

  @impl true
  def handle_event("validate_details", %{"radio_plan" => params}, socket) do
    form =
      (socket.assigns.plan || Operations.new_radio_plan(socket.assigns.operation))
      |> Operations.change_radio_plan(params)
      |> to_form(action: :validate)

    {:noreply, assign(socket, details_form: form)}
  end

  def handle_event("save_details", %{"radio_plan" => params}, socket) do
    case Operations.save_radio_plan(socket.assigns.operation, params) do
      {:ok, plan} ->
        {:noreply,
         socket
         |> put_flash(:info, "Radio plan saved.")
         |> assign(details_form: to_form(Operations.change_radio_plan(plan)))
         |> assign_plan()}

      {:error, changeset} ->
        {:noreply, assign(socket, details_form: to_form(changeset))}
    end
  end

  ## Channels on the plan

  def handle_event("save_channel", %{"channel_id" => id, "channel" => params}, socket) do
    with_channel(socket, id, fn channel ->
      case Operations.update_radio_plan_channel(channel, params) do
        {:ok, saved} ->
          socket |> assign(status: "#{saved.channel_name} saved.") |> assign_plan()

        {:error, changeset} ->
          forms =
            Map.put(socket.assigns.channel_forms, channel.id, channel_form(changeset, channel.id))

          assign(socket, status: "#{channel.channel_name} was not saved.", channel_forms: forms)
      end
    end)
  end

  def handle_event("move_channel", %{"id" => id, "dir" => dir}, socket) when dir in ~w(up down) do
    direction = if dir == "up", do: :up, else: :down

    with_channel(socket, id, fn channel ->
      :ok = Operations.move_radio_plan_channel(socket.assigns.plan, channel.id, direction)
      socket |> assign(status: "#{channel.channel_name} moved #{dir}.") |> assign_plan()
    end)
  end

  def handle_event("remove_channel", %{"id" => id}, socket) do
    with_channel(socket, id, fn channel ->
      {:ok, _} = Operations.remove_radio_plan_channel(channel)
      socket |> assign(status: "#{channel.channel_name} removed.") |> assign_plan()
    end)
  end

  ## Choosing frequencies

  def handle_event("filter_bands", params, socket),
    do: {:noreply, assign(socket, bands: selected_bands(params))}

  def handle_event("select_bands", %{"bands" => "all"}, socket),
    do: {:noreply, assign(socket, bands: Band.keys())}

  def handle_event("select_bands", %{"bands" => "none"}, socket),
    do: {:noreply, assign(socket, bands: [])}

  # The form only holds the frequencies shown, so what was chosen under other
  # bands is kept.
  def handle_event("select_frequencies", params, socket) do
    shown = pickable(socket)
    ticked = MapSet.new(List.wrap(params["frequencies"]), &ParamHelpers.id/1)

    selected =
      socket.assigns.selected
      |> MapSet.difference(shown)
      |> MapSet.union(MapSet.intersection(shown, ticked))

    {:noreply, assign(socket, selected: selected)}
  end

  def handle_event("select_shown", _params, socket),
    do: {:noreply, update(socket, :selected, &MapSet.union(&1, pickable(socket)))}

  def handle_event("select_none", _params, socket),
    do: {:noreply, assign(socket, selected: MapSet.new())}

  def handle_event("add_channels", _params, socket) do
    %{operation: operation, selected: selected, defaults: defaults} = socket.assigns

    {:ok, added} =
      Operations.add_radio_plan_channels(operation, MapSet.to_list(selected), defaults)

    {:noreply,
     socket
     |> assign(
       selected: MapSet.new(),
       status: nil,
       frequencies: Frequencies.list_frequencies()
     )
     |> put_flash(:info, "#{added} #{if added == 1, do: "channel", else: "channels"} added.")
     |> assign_plan()}
  end

  defp pickable(%{assigns: %{frequencies: frequencies, bands: bands, on_plan: on_plan}}) do
    frequencies |> in_bands(bands) |> MapSet.new(& &1.id) |> MapSet.difference(on_plan)
  end

  # Another administrator may have changed the plan since this page loaded.
  defp with_channel(socket, id, fun) do
    id = ParamHelpers.id(id)

    case Enum.find(socket.assigns.channels, &(&1.id == id)) do
      nil -> {:noreply, put_flash(socket, :error, "That channel is no longer on the plan.")}
      channel -> {:noreply, fun.(channel)}
    end
  end
end
