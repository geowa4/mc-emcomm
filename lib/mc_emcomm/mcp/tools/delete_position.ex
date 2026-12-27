defmodule McEmcomm.MCP.Tools.DeletePosition do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.Positions
  alias McEmcomm.MCP.Tools.Present
  alias McEmcomm.Members
  alias McEmcomm.OAuth.Scopes

  @impl true
  def name, do: "delete_position"
  @impl true
  def title, do: "Delete a leadership position"

  @impl true
  def description,
    do:
      "Permanently deletes a vacant leadership position (administrators only). A position " <>
        "someone holds must be vacated first, and one that grants administrator access can " <>
        "only be deleted on the website. Cannot be undone."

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
    with {:ok, position} <- Positions.fetch_for_deletion(args["position_id"]),
         {:ok, deleted} <- Members.delete_position(position) do
      {:ok, Present.leadership_position(deleted)}
    end
  end
end
