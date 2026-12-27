defmodule McEmcomm.MCP.RecordOpAttendanceToolTest do
  @moduledoc "The tool an administrator records another member's attendance with (§28)."
  use McEmcomm.DataCase, async: true

  alias McEmcomm.McEmcommFixtures
  alias McEmcomm.MCP.Context
  alias McEmcomm.MCP.Tools.Registry
  alias McEmcomm.OAuth.Scopes
  alias McEmcomm.Operations

  setup do
    operation = McEmcommFixtures.operation_fixture()
    member = McEmcommFixtures.member_fixture()

    %{
      ctx: context(McEmcommFixtures.admin_scope_fixture()),
      operation: operation,
      member: member,
      args: %{"operation_id" => operation.id, "member_id" => member.id}
    }
  end

  defp context(scope) do
    %Context{
      scope: scope,
      scopes: Scopes.permitted_for(scope),
      client_id: "test-client",
      token_id: System.unique_integer([:positive])
    }
  end

  defp call(ctx, args), do: Registry.call("record_op_attendance", args, ctx)

  defp call!(ctx, args) do
    {:ok, %{"isError" => false, "structuredContent" => structured}} = call(ctx, args)
    structured
  end

  defp error!(ctx, args) do
    {:ok, %{"isError" => true, "content" => [%{"text" => text}]}} = call(ctx, args)
    text
  end

  # The administrator here has no member profile: they are not the one attending.
  test "records the member once", %{ctx: ctx, member: member, operation: op, args: args} do
    recorded = call!(ctx, args)
    assert %{"source" => "admin", "member_id" => id} = recorded
    assert id == member.id

    assert call!(ctx, args) == recorded
    assert length(Operations.list_attendance(op.id)) == 1
  end

  test "returns the member's own record unchanged", %{
    ctx: ctx,
    member: member,
    operation: op,
    args: args
  } do
    {:ok, _} = Operations.record_attendance(op.id, member.id, :manual)
    assert call!(ctx, args)["source"] == "manual"
  end

  test "refuses unknown ids and a member who is not approved", %{
    ctx: ctx,
    operation: op,
    args: args
  } do
    pending = McEmcommFixtures.pending_member_fixture()

    assert error!(ctx, %{args | "operation_id" => 999_999_999}) =~ "Operation 999999999 was not"
    assert error!(ctx, %{args | "member_id" => 999_999_999}) =~ "Member 999999999 was not"
    assert error!(ctx, %{args | "member_id" => pending.id}) =~ "approved member"
    assert Operations.list_attendance(op.id) == []
  end

  test "refuses before the operation starts", %{ctx: ctx, args: args} do
    now = DateTime.utc_now()

    upcoming =
      McEmcommFixtures.operation_fixture(%{
        "starts_at" => DateTime.add(now, 3600, :second),
        "ends_at" => DateTime.add(now, 7200, :second)
      })

    assert error!(ctx, %{args | "operation_id" => upcoming.id}) =~ "hasn't started"
  end

  test "is refused to a member who is not an administrator", %{operation: op, args: args} do
    ctx = context(McEmcommFixtures.member_scope_fixture())

    refute match?({:ok, %{"isError" => false}}, call(ctx, args))
    assert Operations.list_attendance(op.id) == []
  end
end
