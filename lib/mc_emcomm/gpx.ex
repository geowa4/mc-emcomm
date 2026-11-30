defmodule McEmcomm.Gpx do
  @moduledoc """
  Reads the parts of a GPX 1.0/1.1 file the app uses (§31): the lines to draw
  (`trk` and `rte`) and the named points (`wpt`). Elevation, timestamps, and
  extensions — heart rate, cadence, device data — are never read.

  The file is an upload, so it is parsed with `Saxy`'s SAX parser: no DTD
  processing, no external entities, and no atoms created from element names.
  """

  alias McEmcomm.Gpx.Handler

  @typedoc "A `{longitude, latitude}` pair in WGS 84, the order `Geo` uses."
  @type coordinate :: {float(), float()}

  @typedoc """
  One `trk` or `rte`. A track's `trkseg`s stay separate lines (a gap in the
  recording is not a straight line across the map); a `rte` is one line. Only
  lines with at least two points are kept, and a route with none is dropped.
  """
  @type route :: %{name: String.t() | nil, segments: [[coordinate()], ...]}

  @type waypoint :: %{
          name: String.t() | nil,
          description: String.t() | nil,
          point: Geo.Point.t()
        }

  @type t :: %__MODULE__{routes: [route()], waypoints: [waypoint()]}

  defstruct routes: [], waypoints: []

  @doc """
  Parses a GPX document. Points with a missing, malformed, or out-of-range
  `lat`/`lon` are skipped; anything that is not well-formed XML with a `gpx`
  root is `{:error, :invalid_gpx}`. A valid file with nothing usable in it is
  an empty `%McEmcomm.Gpx{}`.
  """
  @spec parse(binary()) :: {:ok, t()} | {:error, :invalid_gpx}
  def parse(xml) when is_binary(xml) do
    case Saxy.parse_string(String.trim_leading(xml, "﻿"), Handler, Handler.new()) do
      {:ok, %{root: "gpx"} = state} ->
        {:ok,
         %__MODULE__{
           routes: Enum.reverse(state.routes),
           waypoints: Enum.reverse(state.waypoints)
         }}

      _not_gpx ->
        {:error, :invalid_gpx}
    end
  end

  @doc "Whether a file name carries the `.gpx` extension (any case)."
  @spec gpx_filename?(term()) :: boolean()
  def gpx_filename?(filename) when is_binary(filename),
    do: filename |> Path.extname() |> String.downcase() == ".gpx"

  def gpx_filename?(_filename), do: false
end
