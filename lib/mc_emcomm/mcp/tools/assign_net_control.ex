defmodule McEmcomm.MCP.Tools.AssignNetControl do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.Present
  alias McEmcomm.Members
  alias McEmcomm.Net
  alias McEmcomm.OAuth.Scopes

  @impl true
  def name, do: "assign_net_control"
  @impl true
  def title, do: "Assign net control"

  @impl true
  def description,
    do:
      "Makes a member net control of a net that is on the air, replacing whoever holds " <>
        "the role. Leave out `member_id` to take net control yourself. Only approved " <>
        "members can be net control; any approved member may assign it, as on the website."

  @impl true
  def input_schema do
    Schemas.object(
      %{
        "net_id" => Schemas.id("Net id from list_active_nets or start_net."),
        "member_id" => Schemas.id("Member id from search_members; defaults to you.")
      },
      ["net_id"]
    )
  end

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
    with {:ok, caller} <- approved_member(context),
         {:ok, session} <- fetch(args["net_id"], &Net.get_session/1, "Net"),
         {:ok, member} <- member(args["member_id"], caller),
         {:ok, updated} <- assign(session, member) do
      {:ok, Present.net(updated)}
    end
  end

  defp member(nil, caller), do: {:ok, caller}
  defp member(id, _caller), do: fetch(id, &Members.get_member/1, "Member")

  defp assign(session, member) do
    case Net.assign_net_control(session, member) do
      {:error, :not_approved} -> {:error, "Only approved members can be net control."}
      result -> result
    end
  end
end
