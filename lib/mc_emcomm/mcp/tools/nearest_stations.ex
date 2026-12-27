defmodule McEmcomm.MCP.Tools.NearestStations do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.Present
  alias McEmcomm.Net
  alias McEmcomm.OAuth.Scopes
  alias McEmcomm.Operations

  @default_limit 10
  @max_limit 50

  @impl true
  def name, do: "nearest_stations"
  @impl true
  def title, do: "Find the stations nearest a place"

  @impl true
  def description,
    do:
      "Ranks who is nearest a place by straight-line distance, nearest first. Give exactly " <>
        "one of net_id or operation_id. With net_id, ranks the stations on that net, which " <>
        "must be on the air; name the place with exactly one of location_id (a location of " <>
        "the operation the net is assigned to, from get_op), default_location_id (from " <>
        "list_locations), or point. With operation_id, name the place with location_id, a " <>
        "location of that operation; ranks the stations on every net on the air for it or, " <>
        "when there is none, approved members by home location. Check ranked_by: when it is " <>
        "home_locations, say that no net is on the air and that these are home locations, " <>
        "not where the members are now. unlocated_count says how many could not be ranked. " <>
        "Anyone with a tactical_call_sign goes by it: answer with that name first."

  @impl true
  def input_schema do
    Schemas.object(%{
      "net_id" => Schemas.id("Net id. Give this or operation_id."),
      "operation_id" => Schemas.id("Operation id. Give this or net_id."),
      "location_id" =>
        Schemas.id(
          "Operation location id, of the operation given or the one the net is assigned to."
        ),
      "default_location_id" => Schemas.id("Catalog (default) location id; only with net_id."),
      "point" => Map.put(Schemas.point(), "description", "A bare point; only with net_id."),
      "limit" => %{
        "type" => "integer",
        "minimum" => 1,
        "maximum" => @max_limit,
        "description" => "How many to return (default #{@default_limit})."
      }
    })
  end

  @impl true
  def output_schema do
    Schemas.object(
      %{
        "ranked_by" =>
          Schemas.string(
            "stations_on_air: stations holds the answer. home_locations: no net is on the " <>
              "air for the operation, and members holds members by home location.",
            enum: ~w(stations_on_air home_locations)
          ),
        "net" => Schemas.nullable(Schemas.net(), "The net asked for; null with operation_id."),
        "nets" => Schemas.array(Schemas.net(), "The nets on the air whose stations are ranked."),
        "target" =>
          Schemas.object(
            %{
              "name" => Schemas.nullable_string("The place's name; null for a bare point."),
              "location" => Schemas.point()
            },
            ["name", "location"]
          ),
        "stations" =>
          Schemas.array(
            Schemas.nearest_station(),
            "Nearest first; empty when ranked_by is home_locations."
          ),
        "members" =>
          Schemas.array(
            Schemas.nearest_member(),
            "Nearest home location first; empty when ranked_by is stations_on_air."
          ),
        "unlocated_count" => %{
          "type" => "integer",
          "minimum" => 0,
          "description" =>
            "Not ranked: stations on the air with no known position or, when ranked_by is " <>
              "home_locations, approved members who have set no home location."
        }
      },
      ~w(ranked_by net nets target stations members unlocated_count)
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
    limit = args["limit"] || @default_limit

    case Map.take(args, ~w(net_id operation_id)) |> Map.to_list() do
      [{"net_id", id}] -> for_net(id, args, limit)
      [{"operation_id", id}] -> for_operation(id, args, limit)
      _none_or_both -> {:error, "Give exactly one of net_id or operation_id."}
    end
  end

  defp for_net(id, args, limit) do
    with {:ok, session} <- fetch(id, &Net.get_session/1, "Net"),
         :ok <- on_air(session),
         {:ok, target} <- target(session, args) do
      nearest = Net.nearest_stations(session, target.point, limit)

      {:ok,
       session |> List.wrap() |> answer(target, nearest) |> Map.put("net", Present.net(session))}
    end
  end

  # As the operation page does: its own locations only, and members by home
  # location when no net is on the air for it (§32).
  defp for_operation(id, args, limit) do
    with {:ok, operation} <- fetch(id, &Operations.get_operation/1, "Operation"),
         {:ok, target} <- operation_target(operation, args) do
      sessions = Net.list_active_sessions_for_operation(operation.id)
      nearest = Net.nearest_for_operation(sessions, target.point, limit)
      planned = Map.new(operation.tactical_call_signs, &{&1.member_id, &1.tactical_call_sign})
      {:ok, answer(sessions, target, nearest, planned)}
    end
  end

  defp answer(sessions, target, nearest, planned \\ %{}) do
    %{
      "ranked_by" => if(nearest[:members], do: "home_locations", else: "stations_on_air"),
      "net" => nil,
      "nets" => Enum.map(sessions, &Present.net/1),
      "target" => %{"name" => target.name, "location" => Present.point(target.point)},
      "stations" => Enum.map(nearest[:stations] || [], &Present.nearest_station/1),
      "members" => Enum.map(nearest[:members] || [], &Present.nearest_member(&1, planned)),
      "unlocated_count" => nearest.unlocated_count
    }
  end

  defp operation_target(operation, args) do
    case Map.take(args, ~w(location_id default_location_id point)) |> Map.to_list() do
      [{"location_id", id}] ->
        case Enum.find(operation.locations, &(&1.id == id)) do
          nil -> {:error, "Location #{id} was not found on operation #{operation.id}."}
          location -> {:ok, %{name: location.name, point: location.point}}
        end

      _none_or_other ->
        {:error,
         "With operation_id, name the place with location_id, a location of that operation, " <>
           "and nothing else."}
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
