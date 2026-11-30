defmodule McEmcomm.MCP.Tools.ListOpRoutes do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.Present
  alias McEmcomm.OAuth.Scopes
  alias McEmcomm.Operations

  @impl true
  def name, do: "list_op_routes"
  @impl true
  def title, do: "List operation routes"

  @impl true
  def description,
    do:
      "Lists the routes drawn on an operation's map (a ride or race course, for example), " <>
        "each with its length and the GPX attachment it was read from. Routes are added by " <>
        "uploading a GPX file on the website; use get_op_attachment_url to download the file."

  @impl true
  def input_schema do
    Schemas.object(
      %{"operation_id" => Schemas.id("Operation id."), "cursor" => Schemas.cursor()},
      ["operation_id"]
    )
  end

  @impl true
  def output_schema, do: Schemas.page(Schemas.operation_route(), "routes")
  @impl true
  def annotations, do: Tool.read_only()
  @impl true
  def required_scope, do: Scopes.operations()
  @impl true
  def required_role, do: :member

  @impl true
  def run(args, _context) do
    with {:ok, op} <- fetch(args["operation_id"], &Operations.get_operation/1, "Operation") do
      attachments = Map.new(op.attachments, &{&1.id, &1})

      page(op.routes, args["cursor"], "routes", fn route ->
        Present.operation_route(route, Map.fetch!(attachments, route.attachment_id))
      end)
    end
  end
end
