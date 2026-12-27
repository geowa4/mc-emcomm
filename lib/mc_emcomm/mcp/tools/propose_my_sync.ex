defmodule McEmcomm.MCP.Tools.ProposeMySync do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.LicenseSync
  alias McEmcomm.OAuth.Scopes

  @impl true
  def name, do: "propose_my_sync"
  @impl true
  def title, do: "Compare my profile with my license"

  @impl true
  def description,
    do:
      "Looks the signed-in member's saved call sign up in license records and returns the " <>
        "changes that would bring their profile (name, license class, address, location) in " <>
        "line, for accept_my_sync. " <> LicenseSync.propose_guidance()

  @impl true
  def input_schema, do: Schemas.no_arguments()
  @impl true
  def output_schema, do: LicenseSync.output_schema()
  @impl true
  def annotations, do: Tool.read_only()
  @impl true
  def required_scope, do: Scopes.member()
  @impl true
  def required_role, do: :member

  @impl true
  def run(_args, context) do
    with {:ok, member} <- approved_member(context),
         do: LicenseSync.propose(member.id, context.scope.user)
  end
end
