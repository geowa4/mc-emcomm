defmodule McEmcomm.MCP.Tools.RecordOpAttendance do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.Present
  alias McEmcomm.Members
  alias McEmcomm.OAuth.Scopes
  alias McEmcomm.Operations

  @impl true
  def name, do: "record_op_attendance"
  @impl true
  def title, do: "Record a member's attendance"

  @impl true
  def description,
    do:
      "Records that an approved member attended an operation (source \"admin\"; " <>
        "administrators only), for someone who was there but did not record it. Works from " <>
        "the operation's start, including after it ends. If the member's attendance is " <>
        "already recorded, that record is returned unchanged. It cannot be removed again, " <>
        "so check the member first. Use mark_op_attendance for your own attendance."

  @impl true
  def input_schema do
    Schemas.object(
      %{
        "operation_id" => Schemas.id("Operation id."),
        "member_id" => Schemas.id("Member id from search_members.")
      },
      ~w(operation_id member_id)
    )
  end

  @impl true
  def output_schema, do: Schemas.attendance()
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
         {:ok, _} <- Operations.record_attendance(op.id, member.id, :admin) do
      # Read back: the member may have had a record already.
      attendance =
        op.id
        |> Operations.list_attendance()
        |> Enum.find(&(&1.member_id == member.id))

      {:ok, Present.attendance(attendance)}
    else
      {:error, :not_approved} ->
        {:error, "Only an approved member's attendance can be recorded."}

      {:error, reason} ->
        {:error, reason}
    end
  end
end
