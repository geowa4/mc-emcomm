defmodule McEmcomm.MCP.Tools.ListPastNets do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.Present
  alias McEmcomm.Net
  alias McEmcomm.OAuth.Scopes

  @impl true
  def name, do: "list_past_nets"
  @impl true
  def title, do: "List past nets"

  @impl true
  def description,
    do:
      "Lists the nets that have ended, newest first. Use a net's id with " <>
        "list_net_checkins to read its log. For nets on the air use list_active_nets."

  @impl true
  def input_schema do
    Schemas.object(%{"cursor" => Schemas.cursor()})
  end

  @impl true
  def output_schema, do: Schemas.page(Schemas.net(), "nets")
  @impl true
  def annotations, do: Tool.read_only()
  @impl true
  def required_scope, do: Scopes.member()
  @impl true
  def required_role, do: :member

  @impl true
  def run(args, _context) do
    page(Net.list_past_sessions(), args["cursor"], "nets", &Present.net/1)
  end
end
