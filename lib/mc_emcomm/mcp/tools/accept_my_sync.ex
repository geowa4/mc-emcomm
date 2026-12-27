defmodule McEmcomm.MCP.Tools.AcceptMySync do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.GetMyProfile
  alias McEmcomm.MCP.Tools.LicenseSync
  alias McEmcomm.Members
  alias McEmcomm.OAuth.Scopes

  @impl true
  def name, do: "accept_my_sync"
  @impl true
  def title, do: "Update my profile from my license"

  @impl true
  def description,
    do:
      "Saves the changes from propose_my_sync that the signed-in member agreed to. Call it " <>
        "only after they have seen the changes and said which to accept. If the license or " <>
        "the profile has changed since, nothing is saved; propose again."

  @impl true
  def input_schema,
    do: Schemas.object(LicenseSync.accept_properties(), ["proposal_id", "fields"])

  @impl true
  def output_schema, do: Schemas.profile()
  @impl true
  def annotations, do: Tool.write(destructive: true)
  @impl true
  def required_scope, do: Scopes.member()
  @impl true
  def required_role, do: :member

  @impl true
  def run(args, context) do
    with {:ok, member} <- approved_member(context),
         {:ok, updated} <- LicenseSync.accept(member.id, args, context.scope.user) do
      {:ok, GetMyProfile.profile(Members.get_member(updated.id), context.scope)}
    end
  end
end
