defmodule McEmcomm.Members.LicenseSyncTest do
  use McEmcomm.DataCase, async: true

  import McEmcomm.CallsignFixtures
  import Mox

  alias McEmcomm.CallsignMock
  alias McEmcomm.McEmcommFixtures
  alias McEmcomm.Members
  alias McEmcomm.Members.LicenseSync

  setup :verify_on_exit!

  setup do
    %{member: McEmcommFixtures.member_fixture(%{call_sign: "W9SYA"})}
  end

  defp answer(body, times \\ 1),
    do: expect(CallsignMock, :fetch, times, fn :callook, _ -> {:ok, body} end)

  defp propose(member), do: LicenseSync.propose(member.id, member.user)

  test "proposes what differs and saves only what is chosen", %{member: member} do
    answer(callook_person())
    assert {:ok, proposal} = propose(member)

    assert [
             %{field: :name, from: "Test Member", to: "Jordan Q McSample"},
             %{field: :license_class, from: nil, to: :amateur_extra},
             %{field: :qth_address, from: nil},
             %{field: :qth_point, from: nil, to: %Geo.Point{coordinates: {-77.61, 43.16}}}
           ] = proposal.changes

    assert Members.get_member!(member.id).license_class == nil

    assert {:ok, saved} = LicenseSync.accept(proposal, [:license_class])
    assert %{license_class: :amateur_extra, name: "Test Member", qth_point: nil} = saved
  end

  test "leaves out values the record lacks and differences of form", %{member: member} do
    {:ok, _} =
      Members.update_profile(member, %{
        name: "jordan q  mcsample",
        license_class: :general,
        qth_address: "1 Example St, Rochester, NY 14604",
        qth_point: %Geo.Point{coordinates: {-77.61001, 43.16001}, srid: 4326}
      })

    answer(callook_person(%{"current" => %{"operClass" => ""}}))
    assert {:ok, %{changes: []} = proposal} = propose(member)
    assert LicenseSync.accept(proposal, LicenseSync.fields()) == {:error, :nothing_chosen}
  end

  test "a club's license proposes nothing", %{member: member} do
    answer(callook_club())
    assert {:ok, %{changes: [], license: %{kind: :club}}} = propose(member)
  end

  test "refuses a proposal that the profile has outrun", %{member: member} do
    answer(callook_person())
    {:ok, proposal} = propose(member)

    {:ok, _} = Members.update_profile(member, %{name: "New Name"})
    assert LicenseSync.accept(proposal, [:license_class]) == {:error, :stale}

    {:ok, _} = Members.update_profile(Members.get_member!(member.id), %{name: "Test Member"})
    {:ok, changed} = Members.update_profile(member, %{call_sign: "W9SYB"})
    assert LicenseSync.accept(proposal, [:license_class]) == {:error, :stale}
    assert changed.license_class == nil
  end

  test "someone who is not an approved member is never looked up", %{member: member} do
    pending = McEmcommFixtures.pending_member_fixture(%{call_sign: "W9SYC"})
    assert propose(pending) == {:error, :not_approved}

    # Nor saved, when they lose their approval between the two steps.
    answer(callook_person())
    {:ok, proposal} = propose(member)
    admin = McEmcommFixtures.admin_scope_fixture().user
    {:ok, _} = Members.transition_status(member, :inactive, admin, "Moved")
    assert LicenseSync.accept(proposal, [:name]) == {:error, :not_approved}
  end

  test "says why there is no record", %{member: member} do
    answer(%{"status" => "INVALID"})
    assert propose(member) == {:error, :not_found}

    no_call_sign = McEmcommFixtures.member_fixture()
    assert propose(no_call_sign) == {:error, :no_call_sign}
  end

  test "limits lookups per person asking", %{member: member} do
    stub(CallsignMock, :fetch, fn :callook, _ -> {:ok, callook_person()} end)

    # Enough to pass the limit even if the minute turns partway through.
    results = for _ <- 1..21, do: propose(member)
    assert {:error, {:rate_limited, seconds}} = Enum.find(results, &match?({:error, _}, &1))
    assert seconds in 1..60
  end
end
