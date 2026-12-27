defmodule McEmcomm.MCP.Tools.ProposeMemberSync do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.LicenseSync
  alias McEmcomm.Members
  alias McEmcomm.OAuth.Scopes

  @impl true
  def name, do: "propose_member_sync"
  @impl true
  def title, do: "Compare a member with their license"

  @impl true
  def description,
    do:
      "Looks an approved member's saved call sign up in license records and returns the " <>
        "changes that would bring their profile (name, license class, address, location) in " <>
        "line, for accept_member_sync (administrators only). " <>
        LicenseSync.propose_guidance()

  @impl true
  def input_schema, do: Schemas.object(%{"member_id" => Schemas.id("Member id.")}, ["member_id"])
  @impl true
  def output_schema, do: LicenseSync.output_schema()
  @impl true
  def annotations, do: Tool.read_only()
  @impl true
  def required_scope, do: Scopes.membership()
  @impl true
  def required_role, do: :admin

  @impl true
  def run(args, context) do
    with {:ok, member} <- fetch(args["member_id"], &Members.get_member/1, "Member"),
         do: LicenseSync.propose(member.id, context.scope.user)
  end
end
