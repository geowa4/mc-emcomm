defmodule McEmcomm.MCP.NetSessionToolsTest do
  @moduledoc """
  The tools for past nets and for changing a net's name, APRS keyword, and
  operation, driven through the registry.
  """
  use McEmcomm.DataCase, async: true

  alias McEmcomm.Accounts.Scope
  alias McEmcomm.McEmcommFixtures
  alias McEmcomm.MCP.Context
  alias McEmcomm.MCP.Tools.Registry
  alias McEmcomm.Net
  alias McEmcomm.OAuth.Scopes
  alias McEmcomm.Operations

  setup do
    member = McEmcommFixtures.member_fixture(%{call_sign: "W2NET"})
    %{member: member, ctx: context(Scope.for_user(member.user))}
  end

  defp context(scope) do
    %Context{
      scope: scope,
      scopes: Scopes.permitted_for(scope),
      client_id: "test-client",
      token_id: System.unique_integer([:positive])
    }
  end

  defp call!(ctx, name, args \\ %{}) do
    {:ok, %{"isError" => false, "structuredContent" => structured}} =
      Registry.call(name, args, ctx)

    structured
  end

  defp error!(ctx, name, args) do
    {:ok, %{"isError" => true, "content" => [%{"text" => text}]}} =
      Registry.call(name, args, ctx)

    text
  end

  # The shared tests cover the declared role; these are the other accounts.
  defp assert_refused(name, args) do
    pending = McEmcommFixtures.pending_member_fixture()

    assert error!(context(Scope.for_user(pending.user)), name, args) =~ "approved member"
  end

  defp end!(net) do
    {:ok, ended} = Net.end_session(net)
    ended
  end

  test "lists ended nets, newest first, with ids list_net_checkins takes", %{
    ctx: ctx,
    member: member
  } do
    older = member |> McEmcommFixtures.net_session_fixture() |> end!()
    newer = member |> McEmcommFixtures.net_session_fixture() |> end!()
    McEmcommFixtures.net_session_fixture(member)

    assert %{"nets" => nets, "next_cursor" => nil} = call!(ctx, "list_past_nets")
    assert Enum.map(nets, & &1["id"]) == [newer.id, older.id]
    assert Enum.all?(nets, &(&1["on_air"] == false and &1["ended_at"]))

    log = call!(ctx, "list_net_checkins", %{"net_id" => older.id})
    assert [%{"call_sign" => "W2NET"}] = log["checkins"]
  end

  test "past nets are paged with a cursor", %{ctx: ctx, member: member} do
    ids = for _ <- 1..51, do: (member |> McEmcommFixtures.net_session_fixture() |> end!()).id

    first = call!(ctx, "list_past_nets")
    assert length(first["nets"]) == 50
    second = call!(ctx, "list_past_nets", %{"cursor" => first["next_cursor"]})
    assert second["next_cursor"] == nil

    assert Enum.map(first["nets"] ++ second["nets"], & &1["id"]) == Enum.reverse(ids)
    assert error!(ctx, "list_past_nets", %{"cursor" => "nope"}) =~ "cursor"
  end

  test "past nets need an approved member" do
    assert_refused("list_past_nets", %{})
  end

  test "renames a net, also after it has ended", %{ctx: ctx, member: member} do
    net = McEmcommFixtures.net_session_fixture(member)

    assert %{"name" => "Storm Net", "on_air" => true} =
             call!(ctx, "rename_net", %{"net_id" => net.id, "name" => "Storm Net"})

    end!(net)

    assert %{"name" => "After Action", "on_air" => false} =
             call!(ctx, "rename_net", %{"net_id" => net.id, "name" => "After Action"})

    assert Net.get_session(net.id).name == "After Action"
  end

  test "renaming refuses a blank name, an unknown net, and accounts without a profile", %{
    ctx: ctx,
    member: member
  } do
    net = McEmcommFixtures.net_session_fixture(member)
    args = %{"net_id" => net.id, "name" => "Other"}

    assert error!(ctx, "rename_net", %{args | "name" => "   "}) =~ "blank"
    assert error!(ctx, "rename_net", %{args | "net_id" => 999_999_999}) =~ "not found"
    admin = context(McEmcommFixtures.admin_scope_fixture())
    assert error!(admin, "rename_net", args) =~ "approved member profile"
    assert_refused("rename_net", args)
    assert Net.get_session(net.id).name == net.name
  end

  test "changes the APRS keyword of a net on the air", %{ctx: ctx, member: member} do
    net = McEmcommFixtures.net_session_fixture(member)
    args = %{"net_id" => net.id, "aprs_keyword" => "STORMX"}

    assert call!(ctx, "set_net_aprs_keyword", args)["aprs_keyword"] == "STORMX"
    assert call!(ctx, "set_net_aprs_keyword", args)["aprs_keyword"] == "STORMX"
    assert Net.get_session(net.id).aprs_keyword == "STORMX"
  end

  test "the keyword is one word, unique on the air, and fixed once the net ends", %{
    ctx: ctx,
    member: member
  } do
    net = McEmcommFixtures.net_session_fixture(member, %{"aprs_keyword" => "MINE"})
    McEmcommFixtures.net_session_fixture(member, %{"aprs_keyword" => "TAKEN"})
    args = %{"net_id" => net.id, "aprs_keyword" => "TWO WORDS"}

    assert error!(ctx, "set_net_aprs_keyword", args) =~ "spaces"

    assert error!(ctx, "set_net_aprs_keyword", %{args | "aprs_keyword" => "taken"}) =~
             "already used"

    admin = context(McEmcommFixtures.admin_scope_fixture())
    other = %{args | "aprs_keyword" => "FRESH"}
    assert error!(admin, "set_net_aprs_keyword", other) =~ "approved member profile"
    assert_refused("set_net_aprs_keyword", other)

    end!(net)
    assert error!(ctx, "set_net_aprs_keyword", other) == "That net has ended."
    assert Net.get_session(net.id).aprs_keyword == "MINE"
  end

  test "assigns, changes, and clears the operation, naming planned stations", %{
    ctx: ctx,
    member: member
  } do
    net = McEmcommFixtures.net_session_fixture(member)
    first = McEmcommFixtures.operation_fixture()
    second = McEmcommFixtures.operation_fixture()
    {:ok, _} = Operations.set_tactical_call_sign(first, member.id, "SAG1")

    assigned = call!(ctx, "set_net_operation", %{"net_id" => net.id, "operation_id" => first.id})
    assert assigned["operation_id"] == first.id

    assert [%{"tactical_call_sign" => "SAG1"}] =
             call!(ctx, "list_net_checkins", %{"net_id" => net.id})["checkins"]

    changed = call!(ctx, "set_net_operation", %{"net_id" => net.id, "operation_id" => second.id})
    assert changed["operation_id"] == second.id

    cleared = call!(ctx, "set_net_operation", %{"net_id" => net.id, "operation_id" => nil})
    assert cleared["operation_id"] == nil

    assert [%{"tactical_call_sign" => "SAG1"}] =
             call!(ctx, "list_net_checkins", %{"net_id" => net.id})["checkins"]
  end

  test "only an operation in progress, only while the net is on the air", %{
    ctx: ctx,
    member: member
  } do
    net = McEmcommFixtures.net_session_fixture(member)
    now = DateTime.utc_now()

    over =
      McEmcommFixtures.operation_fixture(%{
        "starts_at" => DateTime.add(now, -7200),
        "ends_at" => DateTime.add(now, -3600)
      })

    args = %{"net_id" => net.id, "operation_id" => over.id}
    assert error!(ctx, "set_net_operation", args) =~ "must be in progress"

    assert error!(ctx, "set_net_operation", %{args | "operation_id" => 999_999_999}) =~
             "must be in progress"

    current = %{args | "operation_id" => McEmcommFixtures.operation_fixture().id}
    admin = context(McEmcommFixtures.admin_scope_fixture())
    assert error!(admin, "set_net_operation", current) =~ "approved member profile"
    assert_refused("set_net_operation", current)
    assert error!(ctx, "set_net_operation", Map.delete(args, "operation_id")) =~ "operation_id"

    end!(net)
    assert error!(ctx, "set_net_operation", current) == "That net has ended."
    assert Net.get_session(net.id).operation_id == nil
  end
end
