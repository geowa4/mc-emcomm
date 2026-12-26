defmodule McEmcomm.MCP.Tools.AssignPosition do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.Positions
  alias McEmcomm.MCP.Tools.Present
  alias McEmcomm.Members
  alias McEmcomm.OAuth.Scopes

  @impl true
  def name, do: "assign_position"
  @impl true
  def title, do: "Assign a leadership position"

  @impl true
  def description,
    do:
      "Makes an approved member the holder of a leadership position (administrators only). " <>
        "A position has one holder, so this replaces whoever holds it now; the member keeps " <>
        "any other positions. A position that grants administrator access can only be " <>
        "assigned on the website."

  @impl true
  def input_schema do
    Schemas.object(
      %{
        "position_id" => Schemas.id("Position id from list_positions."),
        "member_id" => Schemas.id("Member id from search_members.")
      },
      ["position_id", "member_id"]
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
    with {:ok, position} <- Positions.fetch_for_holder_change(args["position_id"]),
         {:ok, member} <- fetch(args["member_id"], &Members.get_member/1, "Member"),
         {:ok, _member} <- Members.assign_position(member, position) do
      {:ok, Present.leadership_position(Members.get_position(position.id))}
    else
      {:error, :not_approved} -> {:error, "Only approved members can hold positions."}
      {:error, reason} -> {:error, reason}
    end
  end
end
