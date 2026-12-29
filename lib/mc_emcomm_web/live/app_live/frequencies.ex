defmodule McEmcommWeb.AppLive.Frequencies do
  @moduledoc """
  The frequency list for members (§35), filtered by band and printed as an ICS
  217A. The bands live in the URL, and printing covers exactly what is shown.
  """

  use McEmcommWeb, :live_view

  import McEmcommWeb.FrequencyComponents

  alias McEmcomm.Accounts.Scope
  alias McEmcomm.Frequencies
  alias McEmcomm.Frequencies.Band

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     assign(socket,
       page_title: "Frequencies",
       admin?: Scope.admin?(socket.assigns.current_scope)
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    all = Frequencies.list_frequencies()
    bands = bands_param(params["bands"])
    {:noreply, assign(socket, all: all, bands: bands, shown: in_bands(all, bands))}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active_net={@active_net}>
      <.header>
        Frequencies
        <:subtitle>
          Communications Resource Availability Worksheet (ICS 217A). Visible to members only.
        </:subtitle>
        <:actions>
          <.link
            :if={@admin?}
            id="manage-frequencies"
            navigate={~p"/admin/frequencies"}
            class="btn btn-outline"
          >
            Manage frequencies
          </.link>
          <.print_button id="print-217" disabled={@shown == []} />
        </:actions>
      </.header>

      <.band_filter id="frequency-bands" selected={@bands} frequencies={@all} />

      <p id="frequency-count" role="status" class="mt-4 text-sm text-base-content/60">
        Showing {length(@shown)} of {length(@all)} frequencies. Printing covers the ones shown.
      </p>

      <.table
        :if={@shown != []}
        id="frequencies"
        rows={@shown}
        row_id={&"frequency-#{&1.id}"}
        stacked
      >
        <:col :let={f} label="Channel">
          <div class="font-semibold">{f.channel_name}</div>
          <div class="text-sm text-base-content/60">
            {[Band.label(f.band), f.configuration] |> Enum.reject(&is_nil/1) |> Enum.join(" · ")}
          </div>
        </:col>
        <:col :let={f} label="Frequency (tone or NAC)">
          <.tuning label="RX" frequency={f.rx_frequency} width={f.rx_width} tone={f.rx_tone} />
          <.tuning label="TX" frequency={f.tx_frequency} width={f.tx_width} tone={f.tx_tone} />
        </:col>
        <:col :let={f} label="Mode">{mode_label(f.mode)}</:col>
        <:col :let={f} label="Eligible users">{f.eligible_users}</:col>
        <:col :let={f} label="Remarks">{f.remarks}</:col>
      </.table>

      <.ics_217 id="ics-217" frequencies={@shown} bands={@bands} />
    </Layouts.app>
    """
  end

  @impl true
  def handle_event("filter_bands", params, socket),
    do: {:noreply, push_patch(socket, to: path(selected_bands(params)))}

  def handle_event("select_bands", %{"bands" => "all"}, socket),
    do: {:noreply, push_patch(socket, to: path(Band.keys()))}

  def handle_event("select_bands", %{"bands" => "none"}, socket),
    do: {:noreply, push_patch(socket, to: path([]))}

  # No `bands` means all of them, so the plain address shows everything.
  defp bands_param(bands) when is_binary(bands),
    do: selected_bands(%{"bands" => String.split(bands, ",")})

  defp bands_param(_bands), do: Band.keys()

  defp path(bands) do
    cond do
      bands == Band.keys() -> ~p"/app/frequencies"
      bands == [] -> ~p"/app/frequencies?bands=none"
      true -> ~p"/app/frequencies?#{[bands: Enum.join(bands, ",")]}"
    end
  end

  defp mode_label(:A), do: "Analog"
  defp mode_label(:D), do: "Digital"
  defp mode_label(:M), do: "Mixed"
end
