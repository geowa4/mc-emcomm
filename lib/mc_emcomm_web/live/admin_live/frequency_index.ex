defmodule McEmcommWeb.AdminLive.FrequencyIndex do
  @moduledoc "Admin catalog of the frequencies on the ICS 217A (§35)."

  use McEmcommWeb, :live_view

  import McEmcommWeb.FrequencyComponents

  alias McEmcomm.Frequencies
  alias McEmcomm.Frequencies.Band
  alias McEmcomm.Frequencies.Frequency
  alias McEmcommWeb.ParamHelpers

  @widths [{"Narrow (N)", :N}, {"Wide (W)", :W}]
  @modes [{"Analog (A)", :A}, {"Digital (D)", :D}, {"Mixed (M)", :M}]

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(page_title: "Frequencies", bands: Band.options(), widths: @widths, modes: @modes)
     |> close_form()
     |> assign_frequencies()}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active_net={@active_net}>
      <.header>
        Frequencies
        <:subtitle>
          The channels on the ICS 217A, offered when building an operation's ICS 205.
        </:subtitle>
        <:actions>
          <.link id="view-217" navigate={~p"/app/frequencies"} class="btn btn-outline">
            View and print
          </.link>
          <.button id="new-frequency" phx-click="new" class="btn btn-primary">New frequency</.button>
        </:actions>
      </.header>

      <section :if={@form} aria-labelledby="frequency-form-heading" class="mb-8">
        <h2 id="frequency-form-heading" class="text-lg font-semibold">
          {if @editing.id, do: "Edit #{@editing.channel_name}", else: "New frequency"}
        </h2>
        <p class="text-sm text-base-content/60">
          Enter frequencies in MHz as a member's radio is programmed: receive is the repeater's
          output. Leave transmit blank for a receive-only channel, and the width blank where
          neither narrow nor wide applies, such as mesh or HF.
        </p>
        <.form
          for={@form}
          id="frequency-form"
          phx-change="validate"
          phx-submit="save"
          class="mt-2"
        >
          <div class="grid gap-x-4 sm:grid-cols-2">
            <.input
              field={@form[:channel_name]}
              label="Channel name or talkgroup"
              required
              phx-mounted={JS.focus()}
            />
            <.input
              field={@form[:band]}
              type="select"
              label="Frequency band"
              prompt="Choose a band"
              options={@bands}
              required
            />
            <.input
              field={@form[:configuration]}
              label="Channel configuration"
              placeholder="e.g. Repeater, Simplex, Mesh"
            />
            <.input field={@form[:eligible_users]} label="Eligible users" />
          </div>
          <div class="grid gap-x-4 sm:grid-cols-3">
            <.input
              field={@form[:rx_frequency]}
              label="RX frequency (MHz)"
              inputmode="decimal"
              autocomplete="off"
            />
            <.input
              field={@form[:rx_width]}
              type="select"
              label="RX width"
              prompt="Not specified"
              options={@widths}
            />
            <.input field={@form[:rx_tone]} label="RX tone/NAC" />
            <.input
              field={@form[:tx_frequency]}
              label="TX frequency (MHz)"
              inputmode="decimal"
              autocomplete="off"
            />
            <.input
              field={@form[:tx_width]}
              type="select"
              label="TX width"
              prompt="Not specified"
              options={@widths}
            />
            <.input field={@form[:tx_tone]} label="TX tone/NAC" />
          </div>
          <.input field={@form[:mode]} type="select" label="Mode" options={@modes} />
          <.input
            field={@form[:remarks]}
            type="textarea"
            label="Remarks"
            maxlength={Frequency.remarks_max_length()}
          />
          <.button class="btn btn-primary mt-2">Save frequency</.button>
          <button type="button" phx-click="cancel" class="btn btn-ghost mt-2">Cancel</button>
        </.form>
      </section>

      <p :if={@frequencies == []} id="frequencies-empty" class="text-base-content/60">
        No frequencies yet.
      </p>
      <.table
        :if={@frequencies != []}
        id="frequencies"
        rows={@frequencies}
        row_id={&"frequency-#{&1.id}"}
        stacked
      >
        <:col :let={f} label="Channel">
          <div class="font-semibold">{f.channel_name}</div>
          <div class="text-sm text-base-content/60">{Band.label(f.band)}</div>
        </:col>
        <:col :let={f} label="Frequency (tone or NAC)">
          <.tuning label="RX" frequency={f.rx_frequency} width={f.rx_width} tone={f.rx_tone} />
          <.tuning label="TX" frequency={f.tx_frequency} width={f.tx_width} tone={f.tx_tone} />
        </:col>
        <:col :let={f} label="Remarks">{f.remarks}</:col>
        <:action :let={f}>
          <button
            type="button"
            class="link link-hover"
            phx-click="edit"
            phx-value-id={f.id}
            aria-label={"Edit #{f.channel_name}"}
          >
            Edit
          </button>
        </:action>
        <:action :let={f}>
          <button
            type="button"
            class="link link-hover"
            phx-click="delete"
            phx-value-id={f.id}
            data-confirm="Delete this frequency? Radio plans that already use it keep their copy."
            aria-label={"Delete #{f.channel_name}"}
          >
            Delete
          </button>
        </:action>
      </.table>
    </Layouts.app>
    """
  end

  @impl true
  def handle_event("new", _params, socket), do: {:noreply, open_form(socket, %Frequency{})}

  def handle_event("edit", %{"id" => id}, socket) do
    case find(socket, id) do
      nil -> {:noreply, gone(socket)}
      frequency -> {:noreply, open_form(socket, frequency)}
    end
  end

  def handle_event("cancel", _params, socket), do: {:noreply, close_form(socket)}

  def handle_event("validate", %{"frequency" => params}, socket) do
    form =
      socket.assigns.editing |> Frequencies.change_frequency(params) |> to_form(action: :validate)

    {:noreply, assign(socket, form: form)}
  end

  def handle_event("save", %{"frequency" => params}, socket) do
    result =
      case socket.assigns.editing do
        %Frequency{id: nil} -> Frequencies.create_frequency(params)
        frequency -> Frequencies.update_frequency(frequency, params)
      end

    case result do
      {:ok, frequency} ->
        {:noreply,
         socket
         |> put_flash(:info, "#{frequency.channel_name} saved.")
         |> close_form()
         |> assign_frequencies()}

      {:error, changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  def handle_event("delete", %{"id" => id}, socket) do
    case find(socket, id) do
      nil ->
        {:noreply, gone(socket)}

      frequency ->
        {:ok, _} = Frequencies.delete_frequency(frequency)
        socket = if editing?(socket, frequency), do: close_form(socket), else: socket

        {:noreply,
         socket
         |> put_flash(:info, "#{frequency.channel_name} deleted.")
         |> assign_frequencies()}
    end
  end

  defp find(socket, id) do
    case ParamHelpers.known_id(socket.assigns.frequencies, id) do
      nil -> nil
      id -> Frequencies.get_frequency(id)
    end
  end

  defp gone(socket) do
    socket
    |> put_flash(:error, "That frequency is no longer in the list.")
    |> assign_frequencies()
  end

  defp editing?(socket, %{id: id}), do: match?(%{id: ^id}, socket.assigns.editing)

  defp open_form(socket, frequency) do
    assign(socket, editing: frequency, form: to_form(Frequencies.change_frequency(frequency)))
  end

  defp close_form(socket), do: assign(socket, editing: nil, form: nil)

  defp assign_frequencies(socket),
    do: assign(socket, frequencies: Frequencies.list_frequencies())
end
