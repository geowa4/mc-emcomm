defmodule McEmcomm.MCP.Tools.ReorderPositions do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.Present
  alias McEmcomm.Members
  alias McEmcomm.OAuth.Scopes

  @impl true
  def name, do: "reorder_positions"
  @impl true
  def title, do: "Reorder all leadership positions"

  @impl true
  def description,
    do:
      "Sets the display order of all leadership positions at once (administrators only). " <>
        "Give the id of every position exactly once, in the new order; they are numbered " <>
        "from 1. To move a single position to an unused sort order, use update_position."

  @impl true
  def input_schema do
    Schemas.object(
      %{
        "position_ids" =>
          Schemas.array(
            Schemas.id("Position id from list_positions."),
            "Every position id, in the new order."
          )
      },
      ["position_ids"]
    )
  end

  @impl true
  def output_schema do
    Schemas.object(
      %{
        "positions" =>
          Schemas.array(Schemas.leadership_position(), "Every position, in the new order.")
      },
      ["positions"]
    )
  end

  @impl true
  def annotations, do: Tool.write(idempotent: true)
  @impl true
  def required_scope, do: Scopes.membership()
  @impl true
  def required_role, do: :admin

  @impl true
  def run(args, _context) do
    case Members.reorder_positions(args["position_ids"]) do
      :ok ->
        positions = Members.list_positions(holders: :all)
        {:ok, %{"positions" => Enum.map(positions, &Present.leadership_position/1)}}

      {:error, :stale} ->
        {:error,
         "position_ids must hold the id of every current position exactly once; nothing was " <>
           "changed. Get the current ids from list_positions, reading every page."}
    end
  end
end
