defmodule McEmcomm.MCP.Tools.VacateNetControl do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.Present
  alias McEmcomm.Net
  alias McEmcomm.OAuth.Scopes

  @impl true
  def name, do: "vacate_net_control"
  @impl true
  def title, do: "Vacate net control"

  @impl true
  def description,
    do:
      "Leaves the net control role of a net that is on the air vacant. The operator stays " <>
        "checked in. Any approved member may do this, as on the website."

  @impl true
  def input_schema, do: Schemas.object(%{"net_id" => Schemas.id("Net id.")}, ["net_id"])
  @impl true
  def output_schema, do: Schemas.net()
  @impl true
  def annotations, do: Tool.write(destructive: true, idempotent: true)
  @impl true
  def required_scope, do: Scopes.member()
  @impl true
  def required_role, do: :member

  @impl true
  def run(args, context) do
    with {:ok, _member} <- approved_member(context),
         {:ok, session} <- fetch(args["net_id"], &Net.get_session/1, "Net"),
         {:ok, updated} <- Net.vacate_net_control(session) do
      {:ok, Present.net(updated)}
    end
  end
end
