defmodule McEmcomm.MCP.NetCheckinToolsTest do
  @moduledoc """
  Net control, check-out, and check-in editing, driven through the registry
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
    [own] = Net.get_session!(session.id).checkins
    %{member: member, ctx: context(member.user), session: session, own: own}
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

  describe "check_out_station" do
    test "ends the check-in and vacates net control, once", %{
      ctx: ctx,
      session: session,
      own: own
    } do
      args = %{"net_id" => session.id, "checkin_id" => own.id}

      left = call!(ctx, "check_out_station", args)
      assert left["ended_at"]
      assert control(session) == nil
      assert call!(ctx, "check_out_station", args) == left
    end

    test "another station leaving keeps net control", %{
      ctx: ctx,
      member: member,
      session: session
    } do
      {:ok, guest} = Net.check_in(session, %{"call_sign" => "W2GST"})

      left =
        call!(ctx, "check_out_station", %{"net_id" => session.id, "checkin_id" => guest.id})

      assert left["ended_at"]
      assert control(session) == member.id
    end

    test "a check-in of another net is not found", %{ctx: ctx, own: own} do
      elsewhere = McEmcommFixtures.net_session_fixture(McEmcommFixtures.member_fixture())

      assert error!(ctx, "check_out_station", %{
               "net_id" => elsewhere.id,
               "checkin_id" => own.id
             }) == "Check-in #{own.id} was not found on net #{elsewhere.id}."

      assert [%{ended_at: nil}] =
               Enum.filter(Net.get_session!(own.net_session_id).checkins, &(&1.id == own.id))
    end
  end

  describe "edit_checkin" do
    test "a corrected call sign is matched to its member again", %{ctx: ctx, session: session} do
      other = McEmcommFixtures.member_fixture(%{call_sign: "W2RGT"})
      {:ok, checkin} = Net.check_in(session, %{"call_sign" => "W2WRG", "notes" => "mobile"})
      args = %{"net_id" => session.id, "checkin_id" => checkin.id}

      fixed = call!(ctx, "edit_checkin", Map.put(args, "call_sign", "w2rgt"))
      assert fixed["call_sign"] == "W2RGT"
      assert fixed["member_id"] == other.id
      assert fixed["member_name"] == other.name
      assert fixed["notes"] == "mobile"

      unknown = call!(ctx, "edit_checkin", Map.put(args, "call_sign", "W2NON"))
      assert unknown["member_id"] == nil
      assert unknown["member_name"] == nil
    end

    test "changes only what is sent, and null clears", %{ctx: ctx, session: session, own: own} do
      McEmcommFixtures.default_location_fixture(%{name: "Checkpoint Bravo"})
      args = %{"net_id" => session.id, "checkin_id" => own.id}

      edited =
        call!(
          ctx,
          "edit_checkin",
          Map.merge(args, %{
            "notes" => "portable",
            "location" => "checkpoint bravo",
            "tactical_call_sign" => "NET"
          })
        )

      assert edited["notes"] == "portable"
      assert edited["location_name"] == "Checkpoint Bravo"
      assert edited["location"]
      assert edited["tactical_call_sign"] == "NET"
      assert call!(ctx, "edit_checkin", args) == edited

      cleared =
        call!(
          ctx,
          "edit_checkin",
          Map.merge(args, %{
            "notes" => nil,
            "location" => "none",
            "tactical_call_sign" => nil
          })
        )

      assert %{
               "notes" => nil,
               "location_name" => nil,
               "location" => nil,
               "tactical_call_sign" => nil,
               "call_sign" => "W2NCS"
             } = cleared
    end

    test "stays possible after the net has ended", %{ctx: ctx, session: session, own: own} do
      {:ok, _} = Net.end_session(session)

      edited =
        call!(ctx, "edit_checkin", %{
          "net_id" => session.id,
          "checkin_id" => own.id,
          "notes" => "late note"
        })

      assert edited["notes"] == "late note"
      assert edited["ended_at"]
    end

    test "refusals by the context leave the check-in alone", %{
      ctx: ctx,
      session: session,
      own: own
    } do
      {:ok, guest} =
        Net.check_in(session, %{"call_sign" => "W2GST", "tactical_call_sign" => "SAG1"})

      args = %{"net_id" => session.id, "checkin_id" => own.id}

      assert error!(ctx, "edit_checkin", Map.put(args, "tactical_call_sign", "SAG1")) =~
               "already in use on this net by #{guest.call_sign}"

      assert error!(ctx, "edit_checkin", Map.put(args, "call_sign", "  ")) =~ "call_sign"

      assert error!(ctx, "edit_checkin", Map.put(args, "location", "Nowhere")) =~
               "Unknown location"

      assert error!(ctx, "edit_checkin", %{args | "checkin_id" => 999_999_999}) =~
               "was not found"

      assert [%{call_sign: "W2NCS", tactical_call_sign: nil}] =
               Enum.filter(Net.get_session!(session.id).checkins, &(&1.id == own.id))
    end
  end

  describe "who may use them" do
    test "an administrator without a member profile is told so", %{
      session: session,
      own: own,
      member: member
    } do
      ctx = context(McEmcommFixtures.admin_scope_fixture().user)
      net = %{"net_id" => session.id}
      checkin = Map.put(net, "checkin_id", own.id)

      for {name, args} <- [
            {"assign_net_control", Map.put(net, "member_id", member.id)},
            {"vacate_net_control", net},
            {"check_out_station", checkin},
            {"edit_checkin", Map.put(checkin, "notes", "no")}
          ] do
        assert error!(ctx, name, args) =~ "approved member profile"
      end

      assert control(session) == member.id
    end

    test "a pending member is refused", %{session: session, own: own, member: member} do
      pending = McEmcommFixtures.pending_member_fixture()
      ctx = context(pending.user, [Scopes.member()])
      checkin = %{"net_id" => session.id, "checkin_id" => own.id}

      for {name, args} <- [
            {"assign_net_control", %{"net_id" => session.id}},
            {"vacate_net_control", %{"net_id" => session.id}},
            {"check_out_station", checkin},
            {"edit_checkin", checkin}
          ] do
        assert error!(ctx, name, args) =~ "approved member account"
      end

      assert control(session) == member.id
    end
  end
end
