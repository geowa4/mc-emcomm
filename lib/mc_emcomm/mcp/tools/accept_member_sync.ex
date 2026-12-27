defmodule McEmcomm.MCP.Tools.AcceptMemberSync do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.LicenseSync
  alias McEmcomm.MCP.Tools.Present
  alias McEmcomm.Members
  alias McEmcomm.OAuth.Scopes

  @impl true
  def name, do: "accept_member_sync"
  @impl true
  def title, do: "Update a member from their license"

  @impl true
  def description,
    do:
      "Saves the changes from propose_member_sync that the administrator agreed to, on that " <>
        "member's profile (administrators only). Call it only after they have seen the " <>
        "changes and said which to accept. If the license or the profile has changed since, " <>
        "nothing is saved; propose again."

  @impl true
  def input_schema do
    Schemas.object(
      Map.put(LicenseSync.accept_properties(), "member_id", Schemas.id("Member id.")),
      ["member_id", "proposal_id", "fields"]
    )
  end

  @impl true
  def output_schema, do: Schemas.member()
  @impl true
  def annotations, do: Tool.write(destructive: true)
  @impl true
  def required_scope, do: Scopes.membership()
  @impl true
  def required_role, do: :admin

  @impl true
  def run(args, context) do
    with {:ok, member} <- fetch(args["member_id"], &Members.get_member/1, "Member"),
         {:ok, updated} <- LicenseSync.accept(member.id, args, context.scope.user) do
      member = Members.get_member(updated.id)
      {:ok, Present.member(member, Members.list_audit_for_member(member.id))}
    end
  end
end
