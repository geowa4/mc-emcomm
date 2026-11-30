defmodule McEmcomm.Gpx.Handler do
  @moduledoc """
  The `Saxy.Handler` behind `McEmcomm.Gpx.parse/1`. It tracks the element
  stack so that only a `name` or `desc` directly under a `trk`, `rte`, or
  `wpt` is read — route points and extensions carry names of their own — and
  compares element names as strings, so a hostile file cannot create atoms.
  """

  @behaviour Saxy.Handler

  @doc "The initial parser state."
  def new, do: %{root: nil, stack: [], current: nil, text: nil, routes: [], waypoints: []}

  @impl true
  def handle_event(:start_element, {name, attributes}, state) do
    name = local_name(name)
    state = %{state | root: state.root || name}
    state = open(name, List.first(state.stack), attributes, state)
    {:ok, %{state | stack: [name | state.stack]}}
  end

  def handle_event(:characters, chars, %{text: text} = state) when is_binary(text),
    do: {:ok, %{state | text: text <> chars}}

  def handle_event(:end_element, name, %{stack: [_self | stack]} = state) do
    state = %{state | stack: stack}
    {:ok, close(local_name(name), List.first(stack), state)}
  end

  def handle_event(_event, _data, state), do: {:ok, state}

  # Opening tags

  defp open(line, "gpx", _attributes, state) when line in ~w(trk rte),
    do: %{state | current: %{name: nil, segments: [], points: []}}

  defp open("wpt", "gpx", attributes, state),
    do: %{state | current: %{name: nil, description: nil, coordinate: coordinate(attributes)}}

  defp open("trkseg", "trk", _attributes, %{current: %{points: _}} = state),
    do: put_in(state.current.points, [])

  defp open(point, parent, attributes, %{current: %{points: points}} = state)
       when {point, parent} in [{"trkpt", "trkseg"}, {"rtept", "rte"}] do
    case coordinate(attributes) do
      nil -> state
      coordinate -> put_in(state.current.points, [coordinate | points])
    end
  end

  defp open(field, parent, _attributes, %{current: %{}} = state)
       when field in ~w(name desc) and parent in ~w(trk rte wpt),
       do: %{state | text: ""}

  defp open(_name, _parent, _attributes, state), do: state

  # Closing tags

  defp close("name", parent, %{current: %{}, text: text} = state)
       when parent in ~w(trk rte wpt) and is_binary(text),
       do: %{state | current: %{state.current | name: presence(text)}, text: nil}

  defp close("desc", "wpt", %{current: %{}, text: text} = state) when is_binary(text),
    do: %{state | current: %{state.current | description: presence(text)}, text: nil}

  defp close("desc", _parent, state), do: %{state | text: nil}

  defp close("trkseg", "trk", %{current: %{points: points, segments: segments}} = state),
    do: %{state | current: %{state.current | segments: [points | segments], points: []}}

  defp close("rte", "gpx", %{current: %{points: points}} = state),
    do: finish_route(%{state | current: %{state.current | segments: [points]}})

  defp close("trk", "gpx", %{current: %{segments: _}} = state), do: finish_route(state)

  defp close("wpt", "gpx", %{current: %{coordinate: coordinate} = waypoint} = state) do
    waypoints =
      case coordinate do
        nil ->
          state.waypoints

        coordinate ->
          point = %Geo.Point{coordinates: coordinate, srid: 4326}
          entry = %{name: waypoint.name, description: waypoint.description, point: point}
          [entry | state.waypoints]
      end

    %{state | current: nil, waypoints: waypoints}
  end

  defp close(_name, _parent, state), do: state

  # Points and segments are accumulated by prepending, so both are reversed
  # here; a line needs two points to be drawn.
  defp finish_route(%{current: %{name: name, segments: segments}} = state) do
    lines =
      segments
      |> Enum.reverse()
      |> Enum.filter(&match?([_, _ | _], &1))
      |> Enum.map(&Enum.reverse/1)

    routes =
      if lines == [], do: state.routes, else: [%{name: name, segments: lines} | state.routes]

    %{state | current: nil, routes: routes}
  end

  defp coordinate(attributes) do
    with {:ok, lat} <- degrees(attributes, "lat", 90.0),
         {:ok, lng} <- degrees(attributes, "lon", 180.0) do
      {lng, lat}
    else
      :error -> nil
    end
  end

  defp degrees(attributes, key, limit) do
    with {^key, value} <- List.keyfind(attributes, key, 0),
         {number, ""} <- Float.parse(String.trim(value)),
         true <- number >= -limit and number <= limit do
      {:ok, number}
    else
      _missing_or_invalid -> :error
    end
  end

  defp presence(text) do
    case String.trim(text) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  # Some exporters prefix every element (`gpx:trkpt`).
  defp local_name(name), do: name |> String.split(":") |> List.last()
end
