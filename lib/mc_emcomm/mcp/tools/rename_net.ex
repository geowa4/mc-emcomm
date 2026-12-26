defmodule McEmcomm.MCP.Tools.RenameNet do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.Present
  alias McEmcomm.Net
  alias McEmcomm.OAuth.Scopes

  @impl true
  def name, do: "rename_net"
  @impl true
  def title, do: "Rename a net"

  @impl true
  def description,
    do:
      "Renames a net, on the air or ended. Any approved member with a member profile " <>
        "may rename it, as on the website."

  @impl true
  def input_schema do
    Schemas.object(
      %{
        "net_id" => Schemas.id("Net id."),
        "name" => Schemas.string("The new name.", min: 1, max: 160)
      },
      ~w(net_id name)
    )
  end

  @impl true
  def output_schema, do: Schemas.net()
  @impl true
  def annotations, do: Tool.write(idempotent: true)
  @impl true
  def required_scope, do: Scopes.member()
  @impl true
  def required_role, do: :member

  @impl true
  def run(args, context) do
    with {:ok, _member} <- approved_member(context),
         {:ok, session} <- fetch(args["net_id"], &Net.get_session/1, "Net"),
         {:ok, renamed} <- Net.rename_session(session, args["name"]) do
      {:ok, Present.net(renamed)}
    end
  end
end
