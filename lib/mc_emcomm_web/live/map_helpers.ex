defmodule McEmcommWeb.MapHelpers do
  @moduledoc "Shared helpers for building the `data-markers` and `data-routes` JSON payloads consumed by the LeafletMap hook (§12)."

  alias McEmcomm.Operations.OperationRoute

  # Okabe-Ito colors, distinguishable with the common color-vision
  # deficiencies. Routes cycle through them in order; the page also names
  # each route in text next to its color, so color is never the only cue.
  @route_colors ~w(#0072B2 #D55E00 #009E73 #CC79A7 #E69F00 #56B4E9)

  @doc "The OSM tile URL template, from `MC_EMCOMM_MAP_TILE_URL`."
  def tile_url, do: Application.get_env(:mc_emcomm, :map_tile_url)

  @doc "Builds a `%Geo.Point{}` from separate lat/lng floats (as pushed by the LeafletPicker hook)."
  def point(lat, lng) when is_number(lat) and is_number(lng) do
    %Geo.Point{coordinates: {lng, lat}, srid: 4326}
  end

  @doc """
  Parses the `lat`/`lng` a coordinate form submits (strings) or a map click
  pushes (numbers; see `McEmcommWeb.MapComponents.map_picker/1`) into a
  `%Geo.Point{}`, or
  `:error` when either is missing, malformed, or out of range.
  """
  @spec parse_coordinates(map()) :: {:ok, Geo.Point.t()} | :error
  def parse_coordinates(%{"lat" => lat, "lng" => lng}) do
    with {:ok, lat} <- parse_float(lat, -90.0, 90.0),
         {:ok, lng} <- parse_float(lng, -180.0, 180.0) do
      {:ok, point(lat, lng)}
    end
  end

  def parse_coordinates(_params), do: :error

  defp parse_float(value, min, max) when is_binary(value) do
    case Float.parse(String.trim(value)) do
      {float, ""} when float >= min and float <= max -> {:ok, float}
      _invalid -> :error
    end
  end

  defp parse_float(value, min, max) when is_number(value) and value >= min and value <= max,
    do: {:ok, value / 1}

  defp parse_float(_value, _min, _max), do: :error

  @doc "Moves the pin on the `LeafletPicker` map with the given DOM id to `point`."
  def push_point(socket, map_id, %Geo.Point{} = point) do
    Phoenix.LiveView.push_event(socket, "picker:set_point", %{
      id: map_id,
      lat: lat(point),
      lng: lng(point)
    })
  end

  @doc "The message shown when a coordinate form is submitted with unusable values."
  def invalid_coordinates_message,
    do: "Enter a latitude from -90 to 90 and a longitude from -180 to 180."

  def lat(%Geo.Point{coordinates: {_lng, lat}}), do: lat
  def lat(_), do: nil

  def lng(%Geo.Point{coordinates: {lng, _lat}}), do: lng
  def lng(_), do: nil

  @doc "JSON-encodes a list of `%{point:, title:, radius_m:}` maps into the marker payload the hook expects."
  def markers_json(items) do
    items
    |> Enum.filter(&match?(%Geo.Point{}, &1.point))
    |> Enum.map(fn item ->
      %{
        lat: lat(item.point),
        lng: lng(item.point),
        title: item[:title],
        radius_m: item[:radius_m]
      }
    end)
    |> Jason.encode!()
  end

  @doc """
  Pairs each route with its map color, in order. The same pairing drives the
  map (`routes_json/1`) and the text list beside it.
  """
  @spec colored_routes([OperationRoute.t()]) :: [{OperationRoute.t(), String.t()}]
  def colored_routes(routes), do: Enum.zip(routes, Stream.cycle(@route_colors))

  @doc """
  JSON-encodes routes into the `data-routes` payload: `{name, color, lines}`
  with each line a list of `[lat, lng]` pairs rounded to about a meter.
  """
  @spec routes_json([OperationRoute.t()]) :: String.t()
  def routes_json(routes) do
    routes
    |> colored_routes()
    |> Enum.map(fn {route, color} ->
      %{name: route.name, color: color, lines: lines(route.path)}
    end)
    |> Jason.encode!()
  end

  defp lines(%Geo.MultiLineString{coordinates: lines}) do
    Enum.map(lines, fn line ->
      Enum.map(line, fn {lng, lat} -> [Float.round(lat / 1, 5), Float.round(lng / 1, 5)] end)
    end)
  end

  defp lines(_path), do: []

  @doc "A length in meters as miles, e.g. `\"24.9 mi\"`."
  @spec distance_label(number()) :: String.t()
  def distance_label(meters) when is_number(meters),
    do: "#{:erlang.float_to_binary(meters / 1609.344, decimals: 1)} mi"
end
