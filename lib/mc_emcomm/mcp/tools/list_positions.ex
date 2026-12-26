defmodule McEmcomm.MCP.Tools.ListPositions do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.Present
  alias McEmcomm.Members
  alias McEmcomm.OAuth.Scopes

  @impl true
  def name, do: "list_positions"
  @impl true
  def title, do: "List leadership positions"

  @impl true
  def description,
    do:
      "Lists the leadership positions in display order, each with the member who holds it or " <>
        "null when it is vacant (administrators only)."

  @impl true
  def input_schema, do: Schemas.object(%{"cursor" => Schemas.cursor()})

  @impl true
  def output_schema, do: Schemas.page(Schemas.leadership_position(), "positions")
  @impl true
  def annotations, do: Tool.read_only()
  @impl true
  def required_scope, do: Scopes.membership()
  @impl true
  def required_role, do: :admin

  @impl true
  def run(args, _context) do
    [holders: :all]
    |> Members.list_positions()
    |> page(args["cursor"], "positions", &Present.leadership_position/1)
  end
end
