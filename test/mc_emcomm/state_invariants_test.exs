defmodule McEmcomm.StateInvariantsTest do
  @moduledoc """
  Transitions made with a record loaded before somebody else changed it, as
  any page that has been open for a moment does. Races between two requests
  are in `McEmcomm.StateRaceTest`.
  """
  use McEmcomm.DataCase, async: true

  import McEmcomm.McEmcommFixtures

  alias McEmcomm.Members
  alias McEmcomm.Net
  alias McEmcomm.Net.NetCheckin

  # SPEC §4: rejected -> approved is illegal and MUST write nothing.
  test "a rejected member is not approved by an admin who loaded them as pending" do
    %{user: admin} = admin_scope_fixture()
    member = pending_member_fixture()
    loaded_while_pending = Members.get_member!(member.id)

    {:ok, _} =
      Members.transition_status(Members.get_member!(member.id), :rejected, admin, "Not licensed")

    Members.transition_status(loaded_while_pending, :approved, admin)

    assert Members.get_member!(member.id).status == :rejected
    assert [%{to_status: "rejected"}] = Members.list_audit_for_member(member.id)
  end

  # SPEC §14: ending a net ends every open check-in at the net's `ended_at`.
  test "leaving after the net ended does not extend the stint past it" do
    session = net_session_fixture(member_fixture())
    {:ok, loaded_while_open} = Net.check_in(session, %{"call_sign" => "W2LATE"})
    {:ok, ended} = Net.end_session(session)

    Net.check_out(loaded_while_open)

    refute DateTime.after?(Repo.get!(NetCheckin, loaded_while_open.id).ended_at, ended.ended_at)
  end

  # `Net.assign_net_control/2` refuses anyone who is not approved. The spec
  # does not say what deactivating the current operator does.
  test "a deactivated member is not net control of a live net" do
    member = member_fixture()
    session = net_session_fixture(member)

    {:ok, _} = Members.transition_status(member, :inactive, admin_scope_fixture().user, "Left")

    session = Net.get_session!(session.id)
    assert is_nil(session.ended_at)
    refute session.net_control_member_id == member.id
  end

  test "a member who is no longer approved starts no net and takes no net control" do
    loaded_while_approved = member_fixture()
    session = net_session_fixture(member_fixture())
    %{user: admin} = admin_scope_fixture()
    {:ok, _} = Members.transition_status(loaded_while_approved, :inactive, admin, "Left")

    assert {:error, :not_approved} = Net.assign_net_control(session, loaded_while_approved)

    assert {:error, :not_approved} =
             Net.start_session(loaded_while_approved, %{"aprs_keyword" => unique_aprs_keyword()})
  end
end
