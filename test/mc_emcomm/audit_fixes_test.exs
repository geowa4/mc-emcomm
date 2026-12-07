defmodule McEmcomm.AuditFixesTest do
  use McEmcomm.DataCase, async: true

  import Mox

  alias McEmcomm.Accounts
  alias McEmcomm.Assets
  alias McEmcomm.Courses
  alias McEmcomm.McEmcommFixtures
  alias McEmcomm.Members
  alias McEmcomm.Net
  alias McEmcomm.Operations
  alias McEmcomm.StorageMock

  setup :verify_on_exit!

  test "an ended net refuses changes but still replays a recorded check-in" do
    member = McEmcommFixtures.member_fixture()
    session = McEmcommFixtures.net_session_fixture(member)
    attrs = %{"call_sign" => "W2ABC", "idempotency_key" => "once"}
    {:ok, checkin} = Net.check_in(session, attrs)
    {:ok, _ended} = Net.end_session(session)

    # `session` is stale on purpose: it still looks on the air.
    assert {:ok, %{id: id}} = Net.check_in(session, attrs)
    assert id == checkin.id
    assert {:error, :ended} = Net.check_in(session, %{"call_sign" => "W2NEW"})
    assert {:error, :ended} = Net.update_aprs_keyword(session, "late")
    assert {:error, :ended} = Net.assign_operation(session, nil)
    assert {:error, :ended} = Net.assign_net_control(session, member)
    assert {:error, :ended} = Net.vacate_net_control(session)
    assert {:error, :ended} = Net.end_session(session)
  end

  test "updates cannot change an operation's creator or an asset's public id" do
    operation = McEmcommFixtures.operation_fixture()
    other = McEmcomm.AccountsFixtures.user_fixture()
    asset = McEmcommFixtures.asset_fixture()

    {:ok, updated} = Operations.update_operation(operation, %{"created_by_id" => other.id})
    assert updated.created_by_id == operation.created_by_id

    {:ok, renamed} = Assets.update_asset(asset, %{"public_id" => "ZZZZZZ"})
    assert renamed.public_id == asset.public_id
  end

  test "replacing a file or deleting its course removes the stored object" do
    member = McEmcommFixtures.member_fixture()
    course = McEmcommFixtures.course_fixture()

    {:ok, record} =
      Courses.add_member_course(%{
        member_id: member.id,
        course_id: course.id,
        evidence_key: "old",
        evidence_filename: "old.pdf"
      })

    expect(StorageMock, :delete_object, fn "old" -> :ok end)
    {:ok, _} = Courses.update_member_course(record, %{evidence_key: "new"})

    expect(StorageMock, :delete_object, fn "new" -> :ok end)
    {:ok, _} = Courses.delete_course(course)
  end

  test "leaving approved status drops the admin flag" do
    member = McEmcommFixtures.member_fixture()
    {:ok, user} = Accounts.promote_to_admin(member.user)

    {:ok, _} = Members.transition_status(member, :inactive, user, "moved away")

    refute Accounts.get_user!(user.id).is_admin
  end
end
