defmodule McEmcomm.MCP.Tools.SetNetOperation do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.Present
  alias McEmcomm.Net
  alias McEmcomm.OAuth.Scopes

  @impl true
  def name, do: "set_net_operation"
  @impl true
  def title, do: "Assign or clear a net's operation"

  @impl true
  def description,
    do:
      "Assigns a net on the air to an operation, changes it, or clears it with null. " <>
        "The operation must be in progress. Stations on the air that have no tactical " <>
        "call sign take the one the operation plans for them; clearing removes no names. " <>
        "An ended net's operation cannot be changed."

  @impl true
  def input_schema do
    Schemas.object(
      %{
        "net_id" => Schemas.id("Net id from list_active_nets or start_net."),
        "operation_id" =>
          Schemas.nullable(Schemas.id("Operation id from list_ops, or null to clear it."))
      },
      ~w(net_id operation_id)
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
         {:ok, updated} <- Net.assign_operation(session, args["operation_id"]) do
      {:ok, Present.net(updated)}
    end
  end
end
