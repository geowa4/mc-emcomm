defmodule McEmcomm.MCP.PositionToolsTest do
  @moduledoc """
  The leadership position tools, driven through the registry. Positions that
  grant administrator access stay in the browser (SPEC.md §28).
  """
  use McEmcomm.DataCase, async: true, group: :positions

  alias McEmcomm.Accounts.Scope
  alias McEmcomm.McEmcommFixtures
  alias McEmcomm.MCP.Context
  alias McEmcomm.MCP.Tools.Registry
  alias McEmcomm.Members
  alias McEmcomm.OAuth.Scopes

  setup do
    scope = McEmcommFixtures.admin_scope_fixture()

    %{
      member: McEmcommFixtures.member_fixture(%{call_sign: "W2POS"}),
      ctx: %Context{
        scope: scope,
        scopes: Scopes.permitted_for(scope),
        client_id: "test-client",
        token_id: System.unique_integer([:positive])
      }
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

  defp holder_ids(position), do: Enum.map(Members.get_position(position.id).members, & &1.id)

  test "an administrator creates, lists, and edits positions", %{ctx: ctx} do
    first = call!(ctx, "create_position", %{"name" => "Net Manager"})

    assert %{"grants_admin" => false, "notify_on_new_member" => false, "holder" => nil} = first

    second =
      call!(ctx, "create_position", %{"name" => "Trainer", "notify_on_new_member" => true})

    assert second["sort_order"] == first["sort_order"] + 1
    assert second["notify_on_new_member"]
    assert call!(ctx, "list_positions") == %{"positions" => [first, second], "next_cursor" => nil}

    updated =
      call!(ctx, "update_position", %{
        "position_id" => first["id"],
        "name" => "Net Coordinator",
        "sort_order" => second["sort_order"] + 1
      })

    assert updated["name"] == "Net Coordinator"
    assert call!(ctx, "list_positions")["positions"] == [second, updated]

    assert error!(ctx, "create_position", %{"name" => "Trainer"}) =~ "taken"

    assert error!(ctx, "update_position", %{
             "position_id" => first["id"],
             "sort_order" => second["sort_order"]
           }) =~ "taken"
  end

  test "assigning replaces the holder and vacating leaves none", %{ctx: ctx, member: member} do
    position = McEmcommFixtures.position_fixture()
    kept = McEmcommFixtures.position_fixture()
    other = McEmcommFixtures.member_fixture()
    {:ok, _} = Members.assign_position(other, position)
    {:ok, _} = Members.assign_position(member, kept)

    args = %{"position_id" => position.id, "member_id" => member.id}

    for _repeat <- 1..2 do
      assert call!(ctx, "assign_position", args)["holder"] == %{
               "member_id" => member.id,
               "name" => member.name,
               "call_sign" => "W2POS"
             }
    end

    assert Members.get_member(other.id).positions == []
    assert holder_ids(kept) == [member.id]

    for _repeat <- 1..2 do
      assert call!(ctx, "vacate_position", %{"position_id" => position.id})["holder"] == nil
    end

    assert holder_ids(kept) == [member.id]
  end

  test "a position is deleted only once it is vacant", %{ctx: ctx, member: member} do
    position = McEmcommFixtures.position_fixture()
    kept = McEmcommFixtures.position_fixture()
    {:ok, _} = Members.assign_position(member, position)
    args = %{"position_id" => position.id}

    assert error!(ctx, "delete_position", args) =~ "vacate_position"
    assert holder_ids(position) == [member.id]

    call!(ctx, "vacate_position", args)

    assert %{"name" => name, "holder" => nil} = call!(ctx, "delete_position", args)
    assert name == position.name
    assert Enum.map(Members.list_positions(), & &1.id) == [kept.id]
  end

  test "a vacant position that grants admin cannot be deleted", %{ctx: ctx} do
    position = McEmcommFixtures.position_fixture(%{grants_admin: true})

    assert error!(ctx, "delete_position", %{"position_id" => position.id}) =~
             "it can only be deleted on the website, at /admin/positions"

    assert Members.get_position(position.id)
  end

  test "all positions are reordered at once", %{ctx: ctx, member: member} do
    a = McEmcommFixtures.position_fixture()
    b = McEmcommFixtures.position_fixture(%{grants_admin: true})
    c = McEmcommFixtures.position_fixture()
    {:ok, _} = Members.assign_position(member, c)
    order = [c.id, a.id, b.id]

    %{"positions" => positions} =
      call!(ctx, "reorder_positions", %{"position_ids" => order})

    assert Enum.map(positions, &{&1["id"], &1["sort_order"]}) == Enum.zip(order, 1..3)
    assert hd(positions)["holder"]["member_id"] == member.id
    assert call!(ctx, "list_positions")["positions"] == positions
  end

  test "a reorder that does not match the current positions changes nothing", %{ctx: ctx} do
    a = McEmcommFixtures.position_fixture()
    b = McEmcommFixtures.position_fixture()
    before = call!(ctx, "list_positions")

    for ids <- [[], [b.id], [b.id, a.id, a.id], [b.id, a.id, 999_999_999]] do
      assert error!(ctx, "reorder_positions", %{"position_ids" => ids}) =~ "list_positions"
    end

    assert call!(ctx, "list_positions") == before
  end

  test "only an approved member can be assigned", %{ctx: ctx} do
    position = McEmcommFixtures.position_fixture()
    pending = McEmcommFixtures.pending_member_fixture()

    assert error!(ctx, "assign_position", %{
             "position_id" => position.id,
             "member_id" => pending.id
           }) == "Only approved members can hold positions."

    assert holder_ids(position) == []
  end

  test "unknown positions and members are reported", %{ctx: ctx, member: member} do
    position = McEmcommFixtures.position_fixture()

    for {name, args} <- [
          {"update_position", %{"position_id" => 999_999_999}},
          {"vacate_position", %{"position_id" => 999_999_999}},
          {"delete_position", %{"position_id" => 999_999_999}},
          {"assign_position", %{"position_id" => 999_999_999, "member_id" => member.id}},
          {"assign_position", %{"position_id" => position.id, "member_id" => 999_999_999}}
        ] do
      assert error!(ctx, name, args) =~ "999999999 was not found"
    end
  end

  test "the holder of a position that grants admin cannot be changed", %{
    ctx: ctx,
    member: member
  } do
    position = McEmcommFixtures.position_fixture(%{grants_admin: true})
    args = %{"position_id" => position.id, "member_id" => member.id}

    assert error!(ctx, "assign_position", args) =~ "/admin/positions"
    refute member.user |> Scope.for_user() |> Scope.admin?()

    {:ok, _} = Members.assign_position(member, position)

    assert error!(ctx, "vacate_position", %{"position_id" => position.id}) =~ "/admin/positions"
    assert holder_ids(position) == [member.id]
  end

  test "grants_admin can be neither set nor cleared", %{ctx: ctx} do
    plain = McEmcommFixtures.position_fixture()
    granting = McEmcommFixtures.position_fixture(%{grants_admin: true})

    assert error!(ctx, "create_position", %{"name" => "Backdoor", "grants_admin" => true}) =~
             "grants_admin"

    for {position, value} <- [{plain, true}, {granting, false}] do
      assert error!(ctx, "update_position", %{
               "position_id" => position.id,
               "grants_admin" => value
             }) =~ "grants_admin"
    end

    refute Members.get_position(plain.id).grants_admin

    renamed =
      call!(ctx, "update_position", %{"position_id" => granting.id, "name" => "Chief Operator"})

    assert %{"name" => "Chief Operator", "grants_admin" => true} = renamed
  end
end
