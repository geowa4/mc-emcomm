defmodule McEmcomm.MCP.LicenseSyncToolsTest do
  @moduledoc "The license sync tools, driven through the registry (SPEC.md §28, §34)."
  use McEmcomm.DataCase, async: true

  import McEmcomm.CallsignFixtures
  import Mox

  alias McEmcomm.Accounts.Scope
  alias McEmcomm.CallsignMock
  alias McEmcomm.McEmcommFixtures
  alias McEmcomm.MCP.Context
  alias McEmcomm.MCP.Tools.Registry
  alias McEmcomm.Members
  alias McEmcomm.OAuth.Scopes

  setup do
    stub(CallsignMock, :fetch, fn :callook, _ -> {:ok, callook_person()} end)
    member = McEmcommFixtures.member_fixture(%{call_sign: "W9MCA"})

    %{
      member: member,
      ctx: context(Scope.for_user(member.user)),
      admin_ctx: context(McEmcommFixtures.admin_scope_fixture())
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

  defp call!(ctx, name, args \\ %{}) do
    {:ok, %{"isError" => false, "structuredContent" => structured}} =
      Registry.call(name, args, ctx)

    structured
  end

  defp error!(ctx, name, args \\ %{}) do
    {:ok, %{"isError" => true, "content" => [%{"text" => text}]}} =
      Registry.call(name, args, ctx)

    text
  end

  test "a member accepts some of what was proposed", %{ctx: ctx, member: member} do
    proposal = call!(ctx, "propose_my_sync")

    assert %{"call_sign" => "W9MCA", "license" => %{"expired" => false}} = proposal

    assert [
             %{"field" => "name", "from" => "Test Member", "to" => "Jordan Q McSample"},
             %{"field" => "license_class", "from" => nil, "to" => "amateur_extra"},
             %{"field" => "qth_address"},
             %{"field" => "qth", "from" => nil, "to" => %{"lat" => 43.16, "lng" => -77.61}}
           ] = proposal["changes"]

    assert Members.get_member!(member.id).name == "Test Member"

    args = %{"proposal_id" => proposal["proposal_id"], "fields" => ["name", "qth"]}
    profile = call!(ctx, "accept_my_sync", args)

    assert %{"name" => "Jordan Q McSample", "license_class" => nil} = profile
    assert profile["qth"] == %{"lat" => 43.16, "lng" => -77.61}

    # What was accepted is no longer what is proposed.
    assert error!(ctx, "accept_my_sync", args) =~ "out of date"
  end

  test "an administrator accepts for a member", %{admin_ctx: ctx, member: member} do
    proposal = call!(ctx, "propose_member_sync", %{"member_id" => member.id})

    saved =
      call!(ctx, "accept_member_sync", %{
        "member_id" => member.id,
        "proposal_id" => proposal["proposal_id"],
        "fields" => ["license_class"]
      })

    assert %{"license_class" => "amateur_extra", "name" => "Test Member", "qth" => nil} = saved
  end

  test "saves nothing unless the proposal still reads the same", %{ctx: ctx, member: member} do
    id = call!(ctx, "propose_my_sync")["proposal_id"]

    assert error!(ctx, "accept_my_sync", %{"proposal_id" => "0", "fields" => ["name"]}) =~
             "out of date"

    stub(CallsignMock, :fetch, fn :callook, _ ->
      {:ok, callook_person(%{"name" => "SOMEONE ELSE"})}
    end)

    assert error!(ctx, "accept_my_sync", %{"proposal_id" => id, "fields" => ["license_class"]}) =~
             "out of date"

    assert Members.get_member!(member.id).license_class == nil
  end

  test "refuses a field that was not proposed", %{ctx: ctx, member: member} do
    {:ok, _} = Members.update_profile(member, %{license_class: :amateur_extra})
    id = call!(ctx, "propose_my_sync")["proposal_id"]

    args = %{"proposal_id" => id, "fields" => ["name", "license_class"]}
    assert error!(ctx, "accept_my_sync", args) =~ "no change to license_class"
    assert error!(ctx, "accept_my_sync", %{args | "fields" => []}) =~ "Invalid arguments"
    assert Members.get_member!(member.id).name == "Test Member"
  end

  test "a member may not sync anyone through the administrator tools", ctx do
    args = %{"member_id" => ctx.member.id}
    assert error!(ctx.ctx, "propose_member_sync", args) =~ "administrator"

    accept = Map.merge(args, %{"proposal_id" => "x", "fields" => ["name"]})
    assert error!(ctx.ctx, "accept_member_sync", accept) =~ "administrator"
  end

  test "only approved members can be synced", %{admin_ctx: ctx} do
    pending = McEmcommFixtures.pending_member_fixture(%{call_sign: "W9MCB"})
    args = %{"member_id" => pending.id}
    assert error!(ctx, "propose_member_sync", args) =~ "approved"

    accept = Map.merge(args, %{"proposal_id" => "x", "fields" => ["name"]})
    assert error!(ctx, "accept_member_sync", accept) =~ "approved"

    # The administrator here has no profile of their own.
    assert error!(ctx, "propose_my_sync") =~ "approved member profile"

    assert error!(ctx, "accept_my_sync", %{"proposal_id" => "x", "fields" => ["name"]}) =~
             "approved member profile"
  end
end
