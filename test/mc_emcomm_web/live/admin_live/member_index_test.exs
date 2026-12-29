defmodule McEmcommWeb.AdminLive.MemberIndexTest do
  use McEmcommWeb.ConnCase, async: true, group: :positions

  import Phoenix.LiveViewTest

  alias McEmcomm.McEmcommFixtures
  alias McEmcomm.Members

  setup %{conn: conn} do
    scope = McEmcommFixtures.admin_scope_fixture()
    %{conn: log_in_user(conn, scope.user)}
  end

  test "approving a pending member", %{conn: conn} do
    member = McEmcommFixtures.pending_member_fixture(%{name: "Pat Pending"})
    {:ok, lv, _html} = live(conn, ~p"/admin/members")

    lv |> element("button", "Approve") |> render_click()

    assert Members.get_member!(member.id).status == :approved
  end

  test "inviting a member by email approves them", %{conn: conn} do
    {:ok, lv, _html} = live(conn, ~p"/admin/members")

    refute has_element?(lv, "#invite-modal")
    lv |> element("#invite-member") |> render_click()
    assert has_element?(lv, "#invite-form")

    lv
    |> form("#invite-form",
      invitation: %{email: "invitee@example.com", name: "Ivy Invitee", call_sign: "w2inv"}
    )
    |> render_submit()

    refute has_element?(lv, "#invite-modal")

    user = McEmcomm.Accounts.get_user_by_email("invitee@example.com")
    member = Members.get_member_by_user_id(user.id)
    assert member.status == :approved
    assert has_element?(lv, "#members-#{member.id}")
    refute has_element?(lv, "#pending-members-#{member.id}")
  end

  test "inviting a pending member's address approves them", %{conn: conn} do
    pending = McEmcommFixtures.pending_member_fixture()
    {:ok, lv, _html} = live(conn, ~p"/admin/members")

    lv |> element("#invite-member") |> render_click()

    lv
    |> form("#invite-form", invitation: %{email: pending.user.email, name: "Someone Else"})
    |> render_submit()

    refute has_element?(lv, "#invite-modal")
    assert Members.get_member!(pending.id).status == :approved
    assert has_element?(lv, "#members-#{pending.id}")
  end

  test "inviting an approved member's address keeps the form open", %{conn: conn} do
    existing = McEmcommFixtures.member_fixture()
    {:ok, lv, _html} = live(conn, ~p"/admin/members")

    lv |> element("#invite-member") |> render_click()

    lv
    |> form("#invite-form", invitation: %{email: existing.user.email, name: "Someone Else"})
    |> render_submit()

    assert has_element?(lv, "#invite-form")
  end

  test "cancelling the invitation closes the modal", %{conn: conn} do
    {:ok, lv, _html} = live(conn, ~p"/admin/members")

    lv |> element("#invite-member") |> render_click()
    lv |> element("#invite-modal button", "Cancel") |> render_click()

    refute has_element?(lv, "#invite-modal")
  end

  test "rejecting a pending member requires a reason", %{conn: conn} do
    member = McEmcommFixtures.pending_member_fixture()
    {:ok, lv, _html} = live(conn, ~p"/admin/members")

    lv |> element("button", "Reject") |> render_click()
    assert has_element?(lv, "#reason-modal")
    assert has_element?(lv, "#reason-form")

    html =
      lv
      |> form("#reason-form", transition: %{reason: "Not a licensed operator"})
      |> render_submit()

    assert Members.get_member!(member.id).status == :rejected
    assert [audit] = Members.list_audit_for_member(member.id)
    assert audit.reason == "Not a licensed operator"
    refute html =~ "reason-form"
  end

  test "deactivating an approved member and reactivating", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()
    {:ok, lv, _html} = live(conn, ~p"/admin/members")

    lv |> element("button", "Deactivate") |> render_click()

    lv
    |> form("#reason-form", transition: %{reason: "Moved away"})
    |> render_submit()

    assert Members.get_member!(member.id).status == :inactive

    lv |> element("button", "Reactivate") |> render_click()
    assert Members.get_member!(member.id).status == :approved
  end

  test "correcting a deactivated member's email and call sign", %{conn: conn} do
    taken = McEmcommFixtures.member_fixture(%{call_sign: "W2TAKEN"})
    member = McEmcommFixtures.member_fixture(%{call_sign: "W2TYPO"})
    actor = McEmcommFixtures.admin_scope_fixture().user
    {:ok, _} = Members.transition_status(member, :inactive, actor, "Wrong email")

    {:ok, lv, _html} = live(conn, ~p"/admin/members")
    refute has_element?(lv, "#correct-account-#{taken.id}")
    lv |> element("#correct-account-#{member.id}") |> render_click()
    assert has_element?(lv, "#correct-account-form input[value='W2TYPO']")

    correct = fn call_sign ->
      lv
      |> form("#correct-account-form",
        correction: %{email: "right@example.com", call_sign: call_sign}
      )
      |> render_submit()
    end

    assert correct.("W2TAKEN") =~ "has already been taken"
    correct.("W2OK")

    refute has_element?(lv, "#correct-account-modal")
    assert has_element?(lv, "#members-#{member.id}", "W2OK")
    assert McEmcomm.Accounts.get_user_by_email("right@example.com").id == member.user_id
  end

  test "correcting a pending member who was approved meanwhile is refused", %{conn: conn} do
    member = McEmcommFixtures.pending_member_fixture()
    actor = McEmcommFixtures.admin_scope_fixture().user
    {:ok, lv, _html} = live(conn, ~p"/admin/members")
    lv |> element("#correct-account-#{member.id}") |> render_click()

    {:ok, _} = Members.transition_status(member, :approved, actor)

    lv
    |> form("#correct-account-form", correction: %{email: "right@example.com"})
    |> render_submit()

    refute has_element?(lv, "#correct-account-modal")
    assert McEmcomm.Accounts.get_user_by_email("right@example.com") == nil
  end

  test "clicking the modal backdrop cancels the reason prompt", %{conn: conn} do
    McEmcommFixtures.member_fixture()
    {:ok, lv, _html} = live(conn, ~p"/admin/members")

    lv |> element("button", "Deactivate") |> render_click()
    assert has_element?(lv, "#reason-modal")

    lv |> element("#reason-modal .modal-backdrop") |> render_click()
    refute has_element?(lv, "#reason-modal")
  end

  test "reopening a rejected member", %{conn: conn} do
    member = McEmcommFixtures.pending_member_fixture()
    actor = McEmcommFixtures.admin_scope_fixture().user
    {:ok, member} = Members.transition_status(member, :rejected, actor, "incomplete")

    {:ok, lv, _html} = live(conn, ~p"/admin/members")
    lv |> element("button", "Reopen") |> render_click()

    assert Members.get_member!(member.id).status == :pending
  end

  test "assigning and removing a member's positions", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()
    treasurer = McEmcommFixtures.position_fixture(%{name: "Treasurer"})
    ec = McEmcommFixtures.position_fixture(%{name: "Emergency Coordinator"})

    {:ok, lv, _html} = live(conn, ~p"/admin/members")

    lv
    |> element("#positions-form-#{member.id}")
    |> render_change(%{"position_ids" => ["", "#{treasurer.id}", "#{ec.id}"]})

    assert position_names(member) == ["Emergency Coordinator", "Treasurer"]

    lv
    |> element("#positions-form-#{member.id}")
    |> render_change(%{"position_ids" => [""]})

    assert position_names(member) == []
  end

  test "assigning a held position silently takes it over", %{conn: conn} do
    member_a = McEmcommFixtures.member_fixture(%{name: "Avery Holder"})
    member_b = McEmcommFixtures.member_fixture(%{name: "Blake Taker"})
    treasurer = McEmcommFixtures.position_fixture(%{name: "Treasurer"})

    {:ok, lv, _html} = live(conn, ~p"/admin/members")

    lv
    |> element("#positions-form-#{member_a.id}")
    |> render_change(%{"position_ids" => ["", "#{treasurer.id}"]})

    lv
    |> element("#positions-form-#{member_b.id}")
    |> render_change(%{"position_ids" => ["", "#{treasurer.id}"]})

    assert position_names(member_b) == ["Treasurer"]
    assert position_names(member_a) == []

    refute has_element?(
             lv,
             "#positions-form-#{member_a.id} input[value='#{treasurer.id}'][checked]"
           )

    assert has_element?(
             lv,
             "#positions-form-#{member_b.id} input[value='#{treasurer.id}'][checked]"
           )
  end

  test "pending members are listed in their own section above the rest", %{conn: conn} do
    pending = McEmcommFixtures.pending_member_fixture(%{name: "Pat Pending"})
    approved = McEmcommFixtures.member_fixture(%{name: "Alex Approved"})

    {:ok, lv, _html} = live(conn, ~p"/admin/members")

    assert has_element?(lv, "#pending-members tr#pending-members-#{pending.id}")
    refute has_element?(lv, "#members tr#members-#{pending.id}")
    assert has_element?(lv, "#members tr#members-#{approved.id}")
    refute has_element?(lv, "#pending-members-empty")

    lv |> element("#pending-members button", "Approve") |> render_click()

    assert has_element?(lv, "#pending-members-empty")
    assert has_element?(lv, "#members tr#members-#{pending.id}")
  end

  test "an inactive member's unheld position checkboxes are disabled", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()
    actor = McEmcommFixtures.admin_scope_fixture().user
    {:ok, member} = Members.transition_status(member, :inactive, actor, "moved")
    position = McEmcommFixtures.position_fixture(%{name: "Treasurer"})

    {:ok, lv, _html} = live(conn, ~p"/admin/members")

    assert has_element?(
             lv,
             "#positions-form-#{member.id} input[value='#{position.id}'][disabled]"
           )
  end

  defp position_names(member) do
    member.id
    |> Members.get_member!()
    |> McEmcomm.Repo.preload(:positions)
    |> Map.fetch!(:positions)
    |> Enum.map(& &1.name)
    |> Enum.sort()
  end

  test "shows a member's emergency contact", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()

    {:ok, _} =
      Members.update_profile(member, %{
        emergency_contact_name: "Pat Example",
        emergency_contact_phone: "585-555-0100",
        emergency_contact_relation: "Spouse"
      })

    {:ok, lv, _html} = live(conn, ~p"/admin/members")

    assert has_element?(lv, "#emergency-contact-#{member.id}", "Pat Example")
    assert has_element?(lv, "#emergency-contact-#{member.id} a[href='tel:585-555-0100']")
  end

  test "viewing the audit trail opens a modal", %{conn: conn} do
    McEmcommFixtures.pending_member_fixture()
    {:ok, lv, _html} = live(conn, ~p"/admin/members")

    lv |> element("button", "Approve") |> render_click()
    html = lv |> element("button", "Audit") |> render_click()

    assert has_element?(lv, "#audit-modal")
    assert html =~ "pending"
    assert html =~ "approved"
  end

  test "clicking the modal backdrop closes the audit trail", %{conn: conn} do
    McEmcommFixtures.member_fixture()
    {:ok, lv, _html} = live(conn, ~p"/admin/members")

    lv |> element("button", "Audit") |> render_click()
    assert has_element?(lv, "#audit-modal")

    lv |> element("#audit-modal .modal-backdrop") |> render_click()
    refute has_element?(lv, "#audit-modal")
  end

  describe "syncing a member from their license" do
    test "saves what the administrator accepts", %{conn: conn} do
      member = McEmcommFixtures.member_fixture(%{call_sign: "W9ADA"})
      {:ok, lv, _html} = live(conn, ~p"/admin/members")

      Mox.expect(McEmcomm.CallsignMock, :fetch, fn :callook, "W9ADA" ->
        {:ok, McEmcomm.CallsignFixtures.callook_person()}
      end)

      lv |> element("#sync-license-#{member.id}") |> render_click()
      render_async(lv)
      refute has_element?(lv, "#license-change-qth_point[checked]")
      render_submit(element(lv, "#license-sync-form"), %{"fields" => ["name"]})

      refute has_element?(lv, "#license-sync-modal")
      assert has_element?(lv, "#members-#{member.id}", "Jordan Q McSample")
      assert %{license_class: nil, qth_point: nil} = Members.get_member!(member.id)
    end

    test "is refused for someone who is not approved", %{conn: conn} do
      pending = McEmcommFixtures.pending_member_fixture(%{call_sign: "W9ADB"})
      {:ok, lv, _html} = live(conn, ~p"/admin/members")
      refute has_element?(lv, "#sync-license-#{pending.id}")

      render_click(lv, "sync_license", %{"id" => pending.id})
      render_async(lv)
      assert has_element?(lv, "#license-sync-message", "Only an approved member")

      lv |> element("#license-sync-modal button", "Close") |> render_click()
      refute has_element?(lv, "#license-sync-modal")
    end
  end
end
