defmodule McEmcomm.MCP.Tools.UpdatePosition do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.Positions
  alias McEmcomm.MCP.Tools.Present
  alias McEmcomm.Members
  alias McEmcomm.OAuth.Scopes

  @impl true
  def name, do: "update_position"
  @impl true
  def title, do: "Update a leadership position"

  @impl true
  def description,
    do:
      "Renames or reorders a leadership position, or changes whether its holder is emailed " <>
        "about new members (administrators only). Only the fields given change. Whether it " <>
        "grants administrator access can only be changed on the website."

  @impl true
  def input_schema do
    Schemas.object(
      %{
        "position_id" => Schemas.id("Position id from list_positions."),
        "name" => Schemas.string("Name, unique among positions.", min: 1, max: 160),
        "sort_order" =>
          Schemas.sort_order("Display order; must not be in use by another position."),
        "notify_on_new_member" => Schemas.boolean("Email the holder when a new member registers.")
      },
      ["position_id"]
    )
  end

  @impl true
  def output_schema, do: Schemas.leadership_position()
  @impl true
  def annotations, do: Tool.write(idempotent: true)
  @impl true
  def required_scope, do: Scopes.membership()
  @impl true
  def required_role, do: :admin

  @impl true
  def run(args, _context) do
    with {:ok, position} <- fetch(args["position_id"], &Members.get_position/1, "Position"),
         {:ok, updated} <-
           Members.update_position(position, take_attrs(args, Positions.fields())) do
      {:ok, Present.leadership_position(Members.get_position(updated.id))}
    end
  end
end
