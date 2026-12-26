defmodule McEmcomm.MCP.Tools.ListOpWaypoints do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.Present
  alias McEmcomm.MCP.Tools.Waypoints
  alias McEmcomm.OAuth.Scopes

  @impl true
  def name, do: "list_op_waypoints"
  @impl true
  def title, do: "List a GPX file's waypoints"

  @impl true
  def description,
    do:
      "Lists the waypoints in one of an operation's GPX attachments, which can be added as " <>
        "locations with import_op_waypoints (administrators only). Some apps export every " <>
        "turn as a waypoint, so not all of them are places worth adding. Attachment ids " <>
        "come from get_op."

  @impl true
  def input_schema do
    Schemas.object(
      %{
        "operation_id" => Schemas.id("Operation id."),
        "attachment_id" => Schemas.id("Id of a .gpx attachment of the operation."),
        "cursor" => Schemas.cursor()
      },
      ["operation_id", "attachment_id"]
    )
  end

  @impl true
  def output_schema, do: Schemas.page(Schemas.waypoint(), "waypoints")
  @impl true
  def annotations, do: Tool.read_only()
  @impl true
  def required_scope, do: Scopes.operations()
  @impl true
  def required_role, do: :admin

  @impl true
  def run(args, _context) do
    with {:ok, op, waypoints} <- Waypoints.read(args) do
      taken = MapSet.new(op.locations, & &1.name)

      page(waypoints, args["cursor"], "waypoints", fn waypoint ->
        Present.waypoint(waypoint, waypoint.name in taken)
      end)
    end
  end
end
