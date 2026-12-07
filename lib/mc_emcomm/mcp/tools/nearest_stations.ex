defmodule McEmcomm.MCP.Tools.NearestStations do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.Present
  alias McEmcomm.Net
  alias McEmcomm.OAuth.Scopes

  @default_limit 10
  @max_limit 50

  @impl true
  def name, do: "nearest_stations"
  @impl true
  def title, do: "Find the stations nearest a place"

  @impl true
  def description,
    do:
      "Ranks the stations currently on a net by straight-line distance from a place, " <>
        "nearest first. Name the place with exactly one of location_id (a location of the " <>
        "operation the net is assigned to, from get_op), default_location_id (from " <>
        "list_locations), or point. Only stations with a known position are ranked; " <>
        "unlocated_count says how many are on the air without one. A station with a " <>
        "tactical_call_sign goes by it: answer with that name first. Works only while the " <>
        "net is on the air."

  @impl true
  def input_schema do
    Schemas.object(
      %{
        "net_id" => Schemas.id("Net id."),
        "location_id" => Schemas.id("Operation location id; the net must be assigned to it."),
        "default_location_id" => Schemas.id("Catalog (default) location id."),
        "point" => Schemas.point(),
        "limit" => %{
          "type" => "integer",
          "minimum" => 1,
          "maximum" => @max_limit,
          "description" => "How many stations to return (default #{@default_limit})."
        }
      },
      ["net_id"]
    )
  end

  @impl true
  def output_schema do
    Schemas.object(
      %{
        "net" => Schemas.net(),
        "target" =>
          Schemas.object(
            %{
              "name" => Schemas.nullable_string("The place's name; null for a bare point."),
              "location" => Schemas.point()
            },
            ["name", "location"]
          ),
        "stations" => Schemas.array(Schemas.nearest_station(), "Nearest first."),
        "unlocated_count" => %{
          "type" => "integer",
          "minimum" => 0,
          "description" => "Stations on the air with no known position, which are not ranked."
        }
      },
      ~w(net target stations unlocated_count)
    )
  end

  @impl true
  def annotations, do: Tool.read_only()
  @impl true
  def required_scope, do: Scopes.member()
  @impl true
  def required_role, do: :member

  @impl true
  def run(args, _context) do
    with {:ok, session} <- fetch(args["net_id"], &Net.get_session/1, "Net"),
         :ok <- on_air(session),
         {:ok, target} <- target(session, args) do
      nearest = Net.nearest_stations(session, target.point, args["limit"] || @default_limit)

      {:ok,
       %{
         "net" => Present.net(session),
         "target" => %{"name" => target.name, "location" => Present.point(target.point)},
         "stations" => Enum.map(nearest.stations, &Present.nearest_station/1),
         "unlocated_count" => nearest.unlocated_count
       }}
    end
  end

  defp on_air(%{ended_at: nil}), do: :ok

  defp on_air(session),
    do: {:error, "Net #{session.id} has ended, so no stations are on the air to rank."}

  defp target(session, args) do
    case Map.take(args, ~w(location_id default_location_id point)) |> Map.to_list() do
      [{"point", point}] ->
        {:ok, %{name: nil, point: to_point(point)}}

      [{"location_id", id}] ->
        named_target(
          session,
          "op:#{id}",
          "Operation location #{id} was not found on the " <>
            "operation this net is assigned to."
        )

      [{"default_location_id", id}] ->
        named_target(session, "default:#{id}", "Default location #{id} was not found.")

      _none_or_several ->
        {:error, "Give exactly one of location_id, default_location_id, or point."}
    end
  end

  defp named_target(session, ref, not_found) do
    case Net.nearest_target(session, ref) do
      {:ok, target} -> {:ok, target}
      :error -> {:error, not_found}
    end
  end
end
