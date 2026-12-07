defmodule McEmcomm.MCP.Tools.SetOpTacticalCallSign do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.Present
  alias McEmcomm.Members
  alias McEmcomm.OAuth.Scopes
  alias McEmcomm.Operations
  alias McEmcomm.TacticalCallSign

  @impl true
  def name, do: "set_op_tactical_call_sign"
  @impl true
  def title, do: "Plan a member's tactical call sign"

  @impl true
  def description,
    do:
      "Plans the tactical call sign (such as SAG1) an approved member will go by on an " <>
        "operation, replacing the one they had, or removes it with null. The member takes " <>
        "it when they check in to a net assigned to the operation; a station already on " <>
        "the air is renamed with set_net_tactical_call_sign instead. Returns the " <>
        "operation's whole plan."

  @impl true
  def input_schema do
    Schemas.object(
      %{
        "operation_id" => Schemas.id("Operation id."),
        "member_id" => Schemas.id("Member id from search_members."),
        "tactical_call_sign" =>
          Schemas.nullable(
            Schemas.string("The tactical call sign, or null to remove the member's.",
              min: 1,
              max: TacticalCallSign.max_length()
            )
          )
      },
      ~w(operation_id member_id tactical_call_sign)
    )
  end

  @impl true
  def output_schema do
    Schemas.object(
      %{
        "operation_id" => Schemas.id("Operation id."),
        "tactical_call_signs" => Schemas.array(Schemas.tactical_assignment())
      },
      ~w(operation_id tactical_call_signs)
    )
  end

  @impl true
  def annotations, do: Tool.write(idempotent: true)
  @impl true
  def required_scope, do: Scopes.operations()
  @impl true
  def required_role, do: :admin

  @impl true
  def run(args, _context) do
    with {:ok, op} <- fetch(args["operation_id"], &Operations.get_operation/1, "Operation"),
         {:ok, member} <- fetch(args["member_id"], &Members.get_member/1, "Member"),
         :ok <- assignable(member, args["tactical_call_sign"]),
         {:ok, _assignment} <-
           Operations.set_tactical_call_sign(op, member.id, args["tactical_call_sign"]) do
      {:ok,
       %{
         "operation_id" => op.id,
         "tactical_call_signs" =>
           op.id
           |> Operations.list_tactical_call_signs()
           |> Enum.map(&Present.tactical_assignment/1)
       }}
    end
  end

  # Removing is always allowed, so a plan can be tidied after a member leaves.
  defp assignable(_member, nil), do: :ok
  defp assignable(%{status: :approved}, _tactical), do: :ok

  defp assignable(_member, _tactical),
    do: {:error, "Only an approved member can be given a tactical call sign."}
end
