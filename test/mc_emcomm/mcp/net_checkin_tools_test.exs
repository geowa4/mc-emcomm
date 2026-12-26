defmodule McEmcomm.MCP.NetCheckinToolsTest do
  @moduledoc """
  Net control, driven through the registry
  (SPEC.md §14, §28).
  """
  use McEmcomm.DataCase, async: true

  alias McEmcomm.Accounts.Scope
  alias McEmcomm.McEmcommFixtures
  alias McEmcomm.MCP.Context
  alias McEmcomm.MCP.Tools.Registry
  alias McEmcomm.Net
  alias McEmcomm.OAuth.Scopes

  defp context(user, scopes \\ nil) do
    scope = Scope.for_user(user)

    %Context{
      scope: scope,
      scopes: scopes || Scopes.permitted_for(scope),
      client_id: "test-client",
      token_id: System.unique_integer([:positive])
    }
  end

  defp call!(ctx, name, args) do
    {:ok, %{"isError" => false, "structuredContent" => structured}} =
      Registry.call(name, args, ctx)

    structured
  end

  defp error!(ctx, name, args) do
    {:ok, %{"isError" => true, "content" => [%{"text" => text}]}} =
      Registry.call(name, args, ctx)

    text
  end

  setup do
    member = McEmcommFixtures.member_fixture(%{call_sign: "W2NCS"})
    session = McEmcommFixtures.net_session_fixture(member)
    %{member: member, ctx: context(member.user), session: session}
  end

  defp control(session), do: Net.get_session!(session.id).net_control_member_id

  describe "net control" do
    test "is assigned, taken, and vacated", %{ctx: ctx, member: member, session: session} do
      other = McEmcommFixtures.member_fixture()

      net = call!(ctx, "assign_net_control", %{"net_id" => session.id, "member_id" => other.id})
      assert net["net_control_member_id"] == other.id

      net = call!(ctx, "assign_net_control", %{"net_id" => session.id})
      assert net["net_control_member_id"] == member.id

      for _repeat <- 1..2 do
        net = call!(ctx, "vacate_net_control", %{"net_id" => session.id})
        assert net["net_control_member_id"] == nil
      end
    end

    test "only an approved member can be assigned", %{
      ctx: ctx,
      member: member,
      session: session
    } do
      pending = McEmcommFixtures.pending_member_fixture()

      assert error!(ctx, "assign_net_control", %{
               "net_id" => session.id,
               "member_id" => pending.id
             }) == "Only approved members can be net control."

      assert error!(ctx, "assign_net_control", %{
               "net_id" => session.id,
               "member_id" => 999_999_999
             }) =~ "was not found"

      assert control(session) == member.id
    end

    test "an ended net refuses a change", %{ctx: ctx, member: member, session: session} do
      {:ok, _} = Net.end_session(session)
      args = %{"net_id" => session.id}

      assert error!(ctx, "assign_net_control", args) == "That net has ended."
      assert error!(ctx, "vacate_net_control", args) == "That net has ended."
      assert control(session) == member.id
    end
  end

  describe "who may use them" do
    test "an administrator without a member profile is told so", %{
      session: session,
      member: member
    } do
      ctx = context(McEmcommFixtures.admin_scope_fixture().user)
      net = %{"net_id" => session.id}

      for {name, args} <- [
            {"assign_net_control", Map.put(net, "member_id", member.id)},
            {"vacate_net_control", net}
          ] do
        assert error!(ctx, name, args) =~ "approved member profile"
      end

      assert control(session) == member.id
    end

    test "a pending member is refused", %{session: session, member: member} do
      pending = McEmcommFixtures.pending_member_fixture()
      ctx = context(pending.user, [Scopes.member()])

      for {name, args} <- [
            {"assign_net_control", %{"net_id" => session.id}},
            {"vacate_net_control", %{"net_id" => session.id}}
          ] do
        assert error!(ctx, name, args) =~ "approved member account"
      end

      assert control(session) == member.id
    end
  end
end
