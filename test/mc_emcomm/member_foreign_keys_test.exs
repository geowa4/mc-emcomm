defmodule McEmcomm.MemberForeignKeysTest do
  @moduledoc """
  The application never deletes a member row, but the schema still says what
  happens to net and sighting history if one is deleted (SPEC.md §7).
  """
  use McEmcomm.DataCase, async: true

  alias McEmcomm.AccountsFixtures
  alias McEmcomm.McEmcommFixtures
  alias McEmcomm.Net
  alias McEmcomm.Sightings

  test "sightings and check-ins are de-linked and net control is vacated" do
    starter = McEmcommFixtures.member_fixture()
    member = McEmcommFixtures.member_fixture(%{call_sign: "W2DEL"})
    asset = McEmcommFixtures.asset_fixture()

    {:ok, sighting} =
      Sightings.record_visit(AccountsFixtures.user_fixture(), %{
        asset_id: asset.id,
        session_token: "tok",
        visited_at: DateTime.utc_now()
      })

    {:ok, sighting} = Sightings.submit(sighting, %{}, current_member: member)

    {:ok, session} =
      Net.start_session(starter, %{"aprs_keyword" => McEmcommFixtures.unique_aprs_keyword()})

    {:ok, checkin} = Net.check_in(session, %{"call_sign" => "W2DEL"})
    {:ok, session} = Net.assign_net_control(session, member)

    assert [sighting.member_id, checkin.member_id, session.net_control_member_id] ==
             [member.id, member.id, member.id]

    Repo.delete!(member)

    assert Sightings.get!(sighting.id).member_id == nil
    assert %{member_id: nil, call_sign: "W2DEL"} = Repo.get!(Net.NetCheckin, checkin.id)
    assert Net.get_session!(session.id).net_control_member_id == nil
  end

  test "a member who started a net cannot be deleted" do
    member = McEmcommFixtures.member_fixture()

    {:ok, _session} =
      Net.start_session(member, %{"aprs_keyword" => McEmcommFixtures.unique_aprs_keyword()})

    assert_raise Ecto.ConstraintError, fn -> Repo.delete!(member) end
  end
end
