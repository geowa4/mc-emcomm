defmodule McEmcomm.MCP.Tools.ImportOpWaypoints do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.Present
  alias McEmcomm.MCP.Tools.Waypoints
  alias McEmcomm.OAuth.Scopes
  alias McEmcomm.Operations

  @max_names 100

  @impl true
  def name, do: "import_op_waypoints"
  @impl true
  def title, do: "Add GPX waypoints as locations"

  @impl true
  def description,
    do:
      "Adds chosen waypoints of a GPX attachment to its operation as geofenced locations " <>
        "(administrators only). Name each one as list_op_waypoints returns it, at most " <>
        "#{@max_names} per call. A name the operation already uses is skipped; a name the " <>
        "file does not have refuses the whole call. Returns all of the operation's locations."

  @impl true
  def input_schema do
    names =
      Schemas.string("Waypoint name.", min: 1)
      |> Schemas.array("Names of the waypoints to add, from list_op_waypoints.")
      |> Map.merge(%{"minItems" => 1, "maxItems" => @max_names})

    Schemas.object(
      %{
        "operation_id" => Schemas.id("Operation id."),
        "attachment_id" => Schemas.id("Id of a .gpx attachment of the operation."),
        "names" => names,
        "geofence_radius_m" => %{
          "type" => "integer",
          "minimum" => 1,
          "description" => "Radius in meters for every location added (default 500)."
        }
      },
      ["operation_id", "attachment_id", "names"]
    )
  end

  @impl true
  def output_schema do
    Schemas.object(
      %{
        "added" => count("Locations added."),
        "skipped" => count("Waypoints skipped because the operation already uses the name."),
        "locations" => Schemas.array(Schemas.operation_location())
      },
      ~w(added skipped locations)
    )
  end

  defp count(description),
    do: %{"type" => "integer", "minimum" => 0, "description" => description}

  @impl true
  def annotations, do: Tool.write(idempotent: true)
  @impl true
  def required_scope, do: Scopes.operations()
  @impl true
  def required_role, do: :admin

  @impl true
  def run(args, _context) do
    with {:ok, op, waypoints} <- Waypoints.read(args),
         {:ok, chosen} <- choose(waypoints, args["names"]),
         {:ok, %{added: added, skipped: skipped}} <-
           Operations.import_waypoints(op, chosen, args["geofence_radius_m"] || 500),
         {:ok, op} <- fetch(op.id, &Operations.get_operation/1, "Operation") do
      {:ok,
       %{
         "added" => added,
         "skipped" => skipped,
         "locations" => Enum.map(op.locations, &Present.operation_location/1)
       }}
    end
  end

  # In the file's order, each once however often it was named.
  defp choose(waypoints, names) do
    case Enum.uniq(names) -- Enum.map(waypoints, & &1.name) do
      [] ->
        {:ok, Enum.filter(waypoints, &(&1.name in names))}

      unknown ->
        {:error,
         "The file has no waypoint named #{Enum.map_join(unknown, ", ", &inspect/1)}, so " <>
           "nothing was added; use the names list_op_waypoints returns."}
    end
  end
end
