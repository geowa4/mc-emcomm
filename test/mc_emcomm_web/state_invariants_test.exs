defmodule McEmcommWeb.StateInvariantsTest do
  @moduledoc """
  Invalid states that must not be reachable from a page, including one that
  was opened before the member's status or the operation changed.
  """
  use McEmcommWeb.ConnCase, async: true

  import McEmcomm.AccountsFixtures
  import McEmcomm.McEmcommFixtures
  import Phoenix.LiveViewTest

  alias McEmcomm.AccountMerge
  alias McEmcomm.Members
  alias McEmcomm.Net
  alias McEmcomm.Operations
  alias McEmcomm.Repo
  alias McEmcomm.Sightings

  defp deactivate(member) do
    member = Members.get_member!(member.id)
    {:ok, _} = Members.transition_status(member, :inactive, admin_scope_fixture().user, "Left")
  end

  # SPEC §29: a merge deactivates the other account and retires its profile.
  test "the retired profile of a merged account is not reactivated", %{conn: conn} do
    survivor = member_fixture().user
    other = member_fixture()
    {:ok, _} = AccountMerge.merge(survivor, email_claim_token(survivor, other.user.email), [])
    {:ok, lv, _html} = conn |> log_in_user(admin_scope_fixture().user) |> live(~p"/admin/members")

    # What a Reactivate button would send; the row does not offer one.
    refute has_element?(lv, "#members-#{other.id} button", "Reactivate")
    render_click(lv, "approve", %{"id" => to_string(other.id)})

    assert Members.get_member!(other.id).status == :inactive
  end

  # SPEC §4: transitions are admin-only, and leaving `approved` ends admin
  # access.
  describe "an admin deactivated while the members page is open" do
    setup %{conn: conn} do
      admin = member_fixture()
      admin.user |> Ecto.Changeset.change(is_admin: true) |> Repo.update!()
      pending = pending_member_fixture()

      {:ok, lv, _html} = conn |> log_in_user(admin.user) |> live(~p"/admin/members")
      deactivate(admin)

      %{lv: lv, admin: admin, pending: pending}
    end

    test "approves nobody", %{lv: lv, pending: pending} do
      result = lv |> element("#pending-members-#{pending.id} button", "Approve") |> render_click()

      assert {:error, {:redirect, %{to: "/"}}} = result
      assert Members.get_member!(pending.id).status == :pending
    end

    test "does not reactivate themselves", %{lv: lv, admin: admin} do
      render_click(lv, "approve", %{"id" => to_string(admin.id)})

      assert Members.get_member!(admin.id).status == :inactive
    end
  end

  # SPEC §14: any *approved* member starts a net.
  test "a member deactivated while the console is open starts no net", %{conn: conn} do
    member = member_fixture()
    {:ok, lv, _html} = conn |> log_in_user(member.user) |> live(~p"/app/net")
    deactivate(member)

    lv
    |> form("#start-net-form", net_session: %{name: "Ghost", aprs_keyword: unique_aprs_keyword()})
    |> render_submit()

    assert Net.list_active_sessions() == []
  end

  # SPEC §9.12: RSVPs close when the operation ends.
  test "no RSVP is saved once the operation has ended, however old the page", %{conn: conn} do
    member = member_fixture()
    operation = operation_fixture()
    {:ok, lv, _html} = conn |> log_in_user(member.user) |> live(~p"/app/operations/#{operation}")

    {:ok, _} =
      Operations.update_operation(operation, %{
        "ends_at" => DateTime.add(DateTime.utc_now(), -60, :second)
      })

    lv |> form("#rsvp-form", operation_rsvp: %{response: "yes"}) |> render_submit()

    assert has_element?(lv, "#rsvp-closed")
    assert is_nil(Operations.get_rsvp(operation.id, member.id))
  end

  # SPEC §9.12: "attendance is recorded for whoever shows up". The spec names
  # no window, but nobody has shown up to an operation in the future.
  test "no attendance is recorded before the operation starts", %{conn: conn} do
    now = DateTime.utc_now()

    operation =
      operation_fixture(%{
        "starts_at" => DateTime.add(now, 7, :day),
        "ends_at" => DateTime.add(now, 8, :day)
      })

    {:ok, lv, _html} =
      conn |> log_in_user(member_fixture().user) |> live(~p"/app/operations/#{operation}")

    # What the "Mark my attendance" button will send once it is offered.
    refute has_element?(lv, "button", "Mark my attendance")
    render_click(lv, "mark_attendance", %{})

    assert Operations.list_attendance(operation.id) == []
  end

  describe "a sighting (SPEC §9.1)" do
    @at_site %{"lat" => 43.1568, "lng" => -77.6090, "accuracy" => 5.0}
    @elsewhere %{"lat" => 42.9000, "lng" => -77.2000, "accuracy" => 5.0}

    setup %{conn: conn} do
      asset = asset_fixture()

      {:ok, lv, _html} =
        conn |> log_in_user(member_fixture().user) |> live(~p"/a/#{asset.public_id}/s")

      %{lv: lv, asset: asset}
    end

    defp sighting(asset) do
      [sighting] = Sightings.list_for_asset_admin_view(asset.id)
      sighting
    end

    # The browser may take 10 seconds to answer, and the form does not wait.
    test "is matched to its operation when the location arrives after the form",
         %{lv: lv, asset: asset} do
      operation = operation_fixture()

      lv |> form("#sighting-form") |> render_submit()
      render_hook(lv, "geolocation", @at_site)

      assert sighting(asset).operation_id == operation.id
      assert [_attendance] = Operations.list_attendance(operation.id)
    end

    test "is submitted once", %{lv: lv, asset: asset} do
      here = operation_fixture()

      elsewhere =
        operation_fixture(%{}, %{"point" => geo_point(@elsewhere["lng"], @elsewhere["lat"])})

      render_hook(lv, "geolocation", @at_site)
      lv |> form("#sighting-form") |> render_submit()
      render_hook(lv, "geolocation", @elsewhere)
      render_hook(lv, "submit", %{"sighting" => %{"note" => "again"}})

      assert sighting(asset).operation_id == here.id
      assert Operations.list_attendance(elsewhere.id) == []
    end

    test "is located or denied, not both", %{lv: lv, asset: asset} do
      render_hook(lv, "geolocation", @at_site)
      render_hook(lv, "geolocation_denied", %{})

      sighting = sighting(asset)
      refute sighting.geo_denied and not is_nil(sighting.point)
    end
  end
end
