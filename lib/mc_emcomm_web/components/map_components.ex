defmodule McEmcommWeb.MapComponents do
  @moduledoc """
  Leaflet map components (spec §12).

  Both maps are drawn by JavaScript hooks, so each carries an accessible name
  and, for the picker, a coordinate form that does the same job as clicking:
  a screen-reader or keyboard user can place the point without a pointer.
  """
  use Phoenix.Component

  import McEmcommWeb.CoreComponents

  alias McEmcommWeb.MapHelpers

  @doc """
  A read-only map of markers and, optionally, route lines (§31), named for
  assistive technology. The page is expected to list the same places and
  routes in text nearby.
  """
  attr :id, :string, required: true
  attr :label, :string, required: true, doc: "the accessible name of the map"
  attr :markers_json, :string, required: true

  attr :routes_json, :string,
    default: "[]",
    doc: "route lines from `McEmcommWeb.MapHelpers.routes_json/1`"

  attr :tile_url, :string, default: nil
  attr :rest, :global

  def static_map(assigns) do
    ~H"""
    <div
      id={@id}
      phx-hook="LeafletMap"
      phx-update="ignore"
      class="map-canvas"
      role="region"
      aria-label={@label}
      data-markers={@markers_json}
      data-routes={@routes_json}
      data-tile-url={@tile_url}
      {@rest}
    >
    </div>
    """
  end

  @doc """
  A map for choosing one point, plus a latitude/longitude form.

  Clicking the map pushes `point_selected` with float `lat`/`lng`; submitting
  the form pushes `@on_submit` (default `"set_point"`) with string `lat`/`lng`,
  which `McEmcommWeb.MapHelpers.parse_coordinates/1` turns into floats. After
  handling either, the LiveView calls `McEmcommWeb.MapHelpers.push_point/4` so
  the pin on the map follows.
  """
  attr :id, :string, required: true
  attr :label, :string, required: true, doc: "the accessible name of the map"
  attr :point, :any, default: nil, doc: "the current `%Geo.Point{}` or nil"
  attr :tile_url, :string, default: nil
  attr :on_submit, :string, default: "set_point"

  attr :instructions, :string,
    default: "Click the map to drop a pin, or enter the coordinates below."

  def map_picker(assigns) do
    ~H"""
    <p id={"#{@id}-instructions"} class="text-sm text-base-content/60 mb-1">{@instructions}</p>
    <div
      id={@id}
      phx-hook="LeafletPicker"
      phx-update="ignore"
      class="map-canvas"
      role="application"
      aria-label={@label}
      aria-describedby={"#{@id}-instructions"}
      data-lat={MapHelpers.lat(@point)}
      data-lng={MapHelpers.lng(@point)}
      data-tile-url={@tile_url}
    >
    </div>
    <form
      id={"#{@id}-coordinates"}
      phx-submit={@on_submit}
      class="mt-2 flex gap-2 items-end"
      aria-label={"#{@label}: coordinates"}
    >
      <div class="flex-1 min-w-0">
        <.input
          type="number"
          id={"#{@id}-lat"}
          name="lat"
          label="Latitude"
          value={MapHelpers.lat(@point)}
          step="any"
          min="-90"
          max="90"
          required
        />
      </div>
      <div class="flex-1 min-w-0">
        <.input
          type="number"
          id={"#{@id}-lng"}
          name="lng"
          label="Longitude"
          value={MapHelpers.lng(@point)}
          step="any"
          min="-180"
          max="180"
          required
        />
      </div>
      <button type="submit" class="btn btn-secondary mb-3">Drop pin</button>
    </form>
    """
  end

  @doc """
  The stations on the air nearest to a place (§32), as a ranked text list.

  `nearest` is `nil` (nothing chosen yet: only the live region is rendered,
  so a later answer is announced) or a map with the target's `name` and the
  `stations` and `unlocated_count` of `McEmcomm.Net.nearest_stations/3`.

  A map with `members` instead (`McEmcomm.Members.nearest_members/2`) is the
  operation page's fallback when no net is on the air: members ranked by
  home location.

  A station or member with a tactical call sign (§33) is named by it first,
  with the call sign and name after it. Check-ins carry their own;
  `tactical_call_signs` (`%{member_id => tactical call sign}`, the
  operation's plan) names the members of the fallback list.
  """
  attr :id, :string, default: "nearest-results"
  attr :nearest, :any, default: nil
  attr :tactical_call_signs, :map, default: %{}

  def nearest_stations(assigns) do
    ~H"""
    <div id={@id} aria-live="polite" class="mt-2">
      <div :if={@nearest && @nearest[:members]}>
        <p id="nearest-heading" class="text-sm">
          No net is on the air for this operation, so these are the members whose home location
          (QTH) is nearest to <strong>{@nearest.name}</strong>, in a straight line:
        </p>
        <ol
          :if={@nearest.members != []}
          id="nearest-members"
          class="list bg-base-100 rounded-box border border-base-300 mt-2"
        >
          <li
            :for={row <- @nearest.members}
            id={"nearest-member-#{row.member.id}"}
            class="list-row items-center"
          >
            <div class="list-col-grow">
              <span
                :if={@tactical_call_signs[row.member.id]}
                id={"nearest-member-tactical-#{row.member.id}"}
                class="font-semibold"
              >
                {@tactical_call_signs[row.member.id]} &middot;
              </span>
              <span
                :if={row.member.call_sign}
                class={[
                  "font-mono",
                  if(@tactical_call_signs[row.member.id],
                    do: "text-base-content/60",
                    else: "font-semibold"
                  )
                ]}
              >
                {row.member.call_sign}
              </span>
              <span :if={row.member.call_sign}>&middot;</span>
              {row.member.name}
              <span class="text-base-content/60">&middot; at QTH</span>
            </div>
            <span class="tabular-nums">{MapHelpers.distance_label(row.distance_m)}</span>
          </li>
        </ol>
        <p :if={@nearest.members == []} id="nearest-empty" class="text-base-content/60 mt-2">
          No member has set a home location.
        </p>
        <p
          :if={@nearest.unlocated_count > 0}
          id="nearest-unlocated"
          class="text-sm text-base-content/60 mt-1"
        >
          {no_qth_label(@nearest.unlocated_count)}
        </p>
      </div>
      <div :if={@nearest && !@nearest[:members]}>
        <p id="nearest-heading" class="text-sm">
          Stations on the net nearest to <strong>{@nearest.name}</strong>, in a straight line:
        </p>
        <ol
          :if={@nearest.stations != []}
          id="nearest-stations"
          class="list bg-base-100 rounded-box border border-base-300 mt-2"
        >
          <li
            :for={station <- @nearest.stations}
            id={"nearest-station-#{station.checkin.id}"}
            class="list-row items-center"
          >
            <div class="list-col-grow">
              <span
                :if={station.checkin.tactical_call_sign}
                id={"nearest-station-tactical-#{station.checkin.id}"}
                class="font-semibold"
              >
                {station.checkin.tactical_call_sign} &middot;
              </span>
              <span class={[
                "font-mono",
                if(station.checkin.tactical_call_sign,
                  do: "text-base-content/60",
                  else: "font-semibold"
                )
              ]}>
                {station.checkin.call_sign}
              </span>
              <span :if={station.checkin.member}>&middot; {station.checkin.member.name}</span>
              <span :if={station.checkin.location_name} class="text-base-content/60">
                &middot; at {station.checkin.location_name}
              </span>
            </div>
            <span class="tabular-nums">{MapHelpers.distance_label(station.distance_m)}</span>
          </li>
        </ol>
        <p :if={@nearest.stations == []} id="nearest-empty" class="text-base-content/60 mt-2">
          No station on the net has a known position.
        </p>
        <p
          :if={@nearest.unlocated_count > 0}
          id="nearest-unlocated"
          class="text-sm text-base-content/60 mt-1"
        >
          {unlocated_label(@nearest.unlocated_count)}
        </p>
      </div>
    </div>
    """
  end

  defp unlocated_label(1), do: "1 station on the net has no known position and is not ranked."

  defp unlocated_label(count),
    do: "#{count} stations on the net have no known position and are not ranked."

  defp no_qth_label(1), do: "1 member has set no home location and is not ranked."

  defp no_qth_label(count),
    do: "#{count} members have set no home location and are not ranked."
end
