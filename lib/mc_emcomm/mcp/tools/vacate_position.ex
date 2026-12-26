defmodule McEmcomm.MCP.Tools.VacatePosition do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.Positions
  alias McEmcomm.MCP.Tools.Present
  alias McEmcomm.Members
  alias McEmcomm.OAuth.Scopes

  @impl true
  def name, do: "vacate_position"
  @impl true
  def title, do: "Vacate a leadership position"

  @impl true
  def description,
    do:
      "Removes the holder of a leadership position, leaving it vacant (administrators only). " <>
        "A position that grants administrator access can only be vacated on the website."

  @impl true
  def input_schema do
    Schemas.object(
      %{"position_id" => Schemas.id("Position id from list_positions.")},
      ["position_id"]
    )
  end

  @impl true
  def output_schema, do: Schemas.leadership_position()
  @impl true
  def annotations, do: Tool.write(destructive: true, idempotent: true)
  @impl true
  def required_scope, do: Scopes.membership()
  @impl true
  def required_role, do: :admin

  @impl true
  def run(args, _context) do
    with {:ok, position} <- Positions.fetch_for_holder_change(args["position_id"]) do
      :ok = Members.vacate_position(position)
      {:ok, Present.leadership_position(Members.get_position(position.id))}
    end
  end
end
