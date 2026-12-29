defmodule McEmcommWeb.FrequencyComponents do
  @moduledoc """
  The band filter and the ICS 217A and ICS 205 forms (§35), with the helpers
  that write a frequency the way the forms ask for it.
  """

  use Phoenix.Component

  alias McEmcomm.Frequencies.Band
  alias McEmcomm.Operations.RadioPlan
  alias Phoenix.LiveView.JS

  @rows_per_217_sheet 15
  @min_205_rows 8

  ## Band filter

  @doc """
  A checkbox per band, with buttons for all and none. The LiveView handles
  `filter_bands` (`selected_bands/1` reads its params) and `select_bands`,
  whose `bands` value is `all` or `none`.
  """
  attr :id, :string, required: true
  attr :selected, :list, required: true, doc: "the band keys that are ticked"
  attr :frequencies, :list, required: true, doc: "counted per band"

  def band_filter(assigns) do
    assigns =
      assign(assigns,
        bands: Band.keys(),
        counts: Enum.frequencies_by(assigns.frequencies, & &1.band)
      )

    ~H"""
    <form id={@id} phx-change="filter_bands" phx-submit="filter_bands">
      <fieldset>
        <legend class="font-semibold">Frequency bands</legend>
        <div class="mt-1 flex gap-2">
          <button
            id={"#{@id}-all"}
            type="button"
            class="btn btn-sm btn-outline"
            phx-click="select_bands"
            phx-value-bands="all"
          >
            Select all <span class="sr-only">bands</span>
          </button>
          <button
            id={"#{@id}-none"}
            type="button"
            class="btn btn-sm btn-outline"
            phx-click="select_bands"
            phx-value-bands="none"
          >
            Select none <span class="sr-only">of the bands</span>
          </button>
        </div>
        <input type="hidden" name="bands[]" value="" />
        <div class="mt-2 flex flex-wrap gap-x-4 gap-y-2">
          <label
            :for={band <- @bands}
            for={"#{@id}-#{dom_key(band)}"}
            class="flex items-center gap-2 text-sm"
          >
            <input
              type="checkbox"
              id={"#{@id}-#{dom_key(band)}"}
              name="bands[]"
              value={band}
              checked={band in @selected}
              class="checkbox checkbox-sm"
            />
            {Band.label(band)}
            <span class="text-base-content/60">
              {Map.get(@counts, band, 0)}<span class="sr-only"> listed</span>
            </span>
          </label>
        </div>
      </fieldset>
    </form>
    """
  end

  # "1.25m" would read as a class in a CSS selector.
  defp dom_key(band), do: band |> to_string() |> String.replace(".", "-")

  @doc "The bands a `filter_bands` event ticked, in display order. Unknown names are ignored."
  @spec selected_bands(map()) :: [atom()]
  def selected_bands(%{"bands" => names}) when is_list(names),
    do: Enum.filter(Band.keys(), &(to_string(&1) in names))

  def selected_bands(_params), do: []

  @doc "The frequencies listed under one of the bands."
  def in_bands(frequencies, bands), do: Enum.filter(frequencies, &(&1.band in bands))

  ## Writing a frequency

  @doc "A frequency as the forms want it: four decimals, then N or W. Blank when there is none."
  def mhz(nil, _width), do: ""

  def mhz(frequency, width) do
    String.trim_trailing(
      "#{frequency |> Decimal.round(4) |> Decimal.to_string(:normal)} #{width}"
    )
  end

  @doc "Receive and transmit with their tones, for the lists on screen."
  attr :label, :string, required: true
  attr :frequency, :any, required: true
  attr :width, :atom, default: nil
  attr :tone, :string, default: nil

  def tuning(assigns) do
    ~H"""
    <div :if={@frequency || @tone} class="whitespace-nowrap">
      <span class="text-base-content/60">{@label}</span>
      <span class="font-mono">{mhz(@frequency, @width)}</span>
      <span :if={@tone} class="text-sm">({@tone})</span>
    </div>
    """
  end

  @doc "Opens the browser's print dialog, which can also save a PDF."
  attr :id, :string, required: true
  attr :disabled, :boolean, default: false

  def print_button(assigns) do
    ~H"""
    <button
      id={@id}
      type="button"
      class="btn btn-primary"
      disabled={@disabled}
      phx-click={JS.dispatch("mc:print")}
    >
      Print or save PDF
    </button>
    """
  end

  ## ICS 217A

  @doc "The ICS 217A for the given frequencies, one or more landscape sheets. Shown only in print."
  attr :id, :string, required: true
  attr :frequencies, :list, required: true
  attr :bands, :list, required: true, doc: "the band keys it covers, named in the heading"

  def ics_217(assigns) do
    sheets =
      assigns.frequencies
      |> Enum.chunk_every(@rows_per_217_sheet)
      |> Enum.with_index(1)
      |> Enum.map(fn {rows, page} -> {rows, page, @rows_per_217_sheet - length(rows)} end)

    assigns = assign(assigns, sheets: sheets, band_names: band_names(assigns.bands))

    ~H"""
    <div id={@id} class="ics-form ics-print-only">
      <section :for={{rows, page, blank} <- @sheets} class="ics-sheet">
        <table class="ics-217">
          <colgroup>
            <col style="width: 3%" />
            <col style="width: 9%" />
            <col style="width: 14%" />
            <col style="width: 11%" />
            <col style="width: 11%" />
            <col style="width: 7%" />
            <col style="width: 11%" />
            <col style="width: 7%" />
            <col style="width: 6%" />
            <col style="width: 21%" />
          </colgroup>
          <thead>
            <tr class="ics-heading">
              <th colspan="5" class="ics-title">COMMUNICATIONS RESOURCE AVAILABILITY WORKSHEET</th>
              <td colspan="3"><span>Frequency Band</span><br />{@band_names}</td>
              <td colspan="2"><span>Description</span><br />Monroe County ARES/RACES</td>
            </tr>
            <tr class="ics-rule" aria-hidden="true">
              <td colspan="10"></td>
            </tr>
            <tr>
              <th scope="col">Pg No</th>
              <th scope="col">Channel Configuration</th>
              <th scope="col">Channel Name/Trunked Radio System Talkgroup</th>
              <th scope="col">Eligible Users</th>
              <th scope="col">RX Freq &nbsp; N or W</th>
              <th scope="col">RX Tone/NAC</th>
              <th scope="col">TX Freq &nbsp; N or W</th>
              <th scope="col">TX Tone/NAC</th>
              <th scope="col">Mode A, D or M</th>
              <th scope="col">Remarks</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={f <- rows}>
              <td>{page}</td>
              <td>{f.configuration}</td>
              <td>{f.channel_name}</td>
              <td>{f.eligible_users}</td>
              <td>{mhz(f.rx_frequency, f.rx_width)}</td>
              <td>{f.rx_tone}</td>
              <td>{mhz(f.tx_frequency, f.tx_width)}</td>
              <td>{f.tx_tone}</td>
              <td>{f.mode}</td>
              <td>{f.remarks}</td>
            </tr>
            <tr :for={_blank <- List.duplicate(nil, blank)}>
              <td :for={_column <- 1..10}></td>
            </tr>
          </tbody>
        </table>
        <p class="ics-note">
          The convention calls for frequency lists to show four digits after the decimal place,
          followed by either an “N” or a “W”, depending on whether the frequency is narrow or wide
          band. Mode refers to either “A” or “D” indicating analog or digital (e.g. Project 25) or
          “M” indicating mixed mode. All channels are shown as if programmed in a control station,
          mobile or portable radio. Repeater and base stations must be programmed with the Rx and
          Tx reversed.
        </p>
        <p class="ics-footer"><span>ICS 217A</span><span>Page {page} of {length(@sheets)}</span></p>
      </section>
    </div>
    """
  end

  defp band_names(bands) do
    if bands == Band.keys(), do: "All", else: Enum.map_join(bands, ", ", &Band.label/1)
  end

  ## ICS 205

  @doc "The ICS 205 of an operation, on screen and in print."
  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :plan, RadioPlan, required: true, doc: "with its channels"

  def ics_205(assigns) do
    assigns = assign(assigns, :blank, max(@min_205_rows - length(assigns.plan.channels), 0))

    ~H"""
    <div id={@id} class="ics-form" role="region" aria-label="ICS 205" tabindex="0">
      <section class="ics-sheet">
        <h2 class="ics-205-title">INCIDENT RADIO COMMUNICATIONS PLAN (ICS 205)</h2>
        <div class="ics-205-top">
          <div>
            <strong>1. Incident Name:</strong>
            <p>{@title}</p>
          </div>
          <div>
            <strong>2. Date/Time Prepared:</strong>
            <p>Date: {date(@plan.prepared_at)}</p>
            <p>Time: {time(@plan.prepared_at)}</p>
          </div>
          <div>
            <strong>3. Operational Period:</strong>
            <div class="ics-205-period">
              <p>Date From: {date(@plan.period_from)}</p>
              <p>Date To: {date(@plan.period_to)}</p>
              <p>Time From: {time(@plan.period_from)}</p>
              <p>Time To: {time(@plan.period_to)}</p>
            </div>
          </div>
        </div>
        <table class="ics-205">
          <colgroup>
            <col style="width: 5%" />
            <col style="width: 4%" />
            <col style="width: 11%" />
            <col style="width: 14%" />
            <col style="width: 10%" />
            <col style="width: 10%" />
            <col style="width: 7%" />
            <col style="width: 10%" />
            <col style="width: 7%" />
            <col style="width: 6%" />
            <col style="width: 16%" />
          </colgroup>
          <thead>
            <tr>
              <th colspan="11" class="ics-block-title">4. Basic Radio Channel Use:</th>
            </tr>
            <tr>
              <th scope="col">Zone Grp.</th>
              <th scope="col">Ch #</th>
              <th scope="col">Function</th>
              <th scope="col">Channel Name/Trunked Radio System Talkgroup</th>
              <th scope="col">Assignment</th>
              <th scope="col">RX Freq N or W</th>
              <th scope="col">RX Tone/NAC</th>
              <th scope="col">TX Freq N or W</th>
              <th scope="col">TX Tone/NAC</th>
              <th scope="col">Mode (A, D, or M)</th>
              <th scope="col">Remarks</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={c <- @plan.channels}>
              <td>{c.zone_group}</td>
              <td>{c.channel_number}</td>
              <td>{c.function}</td>
              <td>{c.channel_name}</td>
              <td>{c.assignment}</td>
              <td>{mhz(c.rx_frequency, c.rx_width)}</td>
              <td>{c.rx_tone}</td>
              <td>{mhz(c.tx_frequency, c.tx_width)}</td>
              <td>{c.tx_tone}</td>
              <td>{c.mode}</td>
              <td>{c.remarks}</td>
            </tr>
            <tr :for={_blank <- List.duplicate(nil, @blank)}>
              <td :for={_column <- 1..11}></td>
            </tr>
          </tbody>
        </table>
        <div class="ics-205-bottom">
          <div class="ics-205-instructions">
            <strong>5. Special Instructions:</strong>
            <p>{@plan.special_instructions}</p>
          </div>
          <div class="ics-205-prepared">
            <p><strong>6. Prepared by</strong> (Communications Unit Leader)</p>
            <p class="ics-line">Name: <span>{@plan.prepared_by}</span></p>
            <p class="ics-line">Signature: <span></span></p>
          </div>
          <div class="ics-205-footer">
            <p><strong>ICS 205</strong></p>
            <p><strong>IAP Page _____</strong></p>
            <p class="ics-line">Date/Time: <span>{date_time(@plan.prepared_at)}</span></p>
          </div>
        </div>
      </section>
    </div>
    """
  end

  defp date(nil), do: ""
  defp date(at), do: Calendar.strftime(at, "%m/%d/%Y")

  defp time(nil), do: ""
  defp time(at), do: Calendar.strftime(at, "%H:%M")

  defp date_time(nil), do: ""
  defp date_time(at), do: "#{date(at)} #{time(at)}"
end
