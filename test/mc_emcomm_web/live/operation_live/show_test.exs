defmodule McEmcommWeb.OperationLive.ShowTest do
  use McEmcommWeb.ConnCase, async: true

  import Mox
  import Phoenix.LiveViewTest

  alias McEmcomm.McEmcommFixtures
  alias McEmcomm.Operations
  alias McEmcomm.StorageMock

  setup :verify_on_exit!

  test "renders locations, attachments, and attendance", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()
    operation = McEmcommFixtures.operation_fixture()

    {:ok, lv, html} =
      conn |> log_in_user(member.user) |> live(~p"/app/operations/#{operation.id}")

    assert html =~ operation.title
    assert html =~ "Primary Site"
    assert html =~ "No attachments"
    assert html =~ "No recorded attendance yet"
    assert has_element?(lv, "button", "Mark my attendance")
    assert has_element?(lv, "#rsvps-empty")
    assert has_element?(lv, "#rsvp-form")
  end

  test "only an administrator is linked to the operation's admin view", %{conn: conn} do
    admin = McEmcommFixtures.admin_scope_fixture()
    member = McEmcommFixtures.member_fixture()
    operation = McEmcommFixtures.operation_fixture()
    path = ~p"/app/operations/#{operation.id}"

    {:ok, member_lv, _html} = conn |> log_in_user(member.user) |> live(path)
    refute has_element?(member_lv, "#admin-view-link")

    {:ok, admin_lv, _html} = conn |> log_in_user(admin.user) |> live(path)

    assert has_element?(
             admin_lv,
             ~s|#admin-view-link[href="/admin/operations/#{operation.id}/edit"]|
           )
  end

  describe "nearest stations (§32)" do
    defp check_in_at(session, call_sign, lat) do
      location =
        McEmcommFixtures.default_location_fixture(%{
          point: McEmcommFixtures.geo_point(-77.6088, lat)
        })

      {:ok, checkin} =
        McEmcomm.Net.check_in(session, %{
          "call_sign" => call_sign,
          "location_ref" => "default:#{location.id}"
        })

      checkin
    end

    test "ranks the stations on the operation's net and follows it live", %{conn: conn} do
      member = McEmcommFixtures.member_fixture()
      operation = McEmcommFixtures.operation_fixture()
      [location] = operation.locations

      home = McEmcommFixtures.member_fixture(%{name: "Home Station"})

      {:ok, _} =
        McEmcomm.Members.update_profile(home, %{qth_point: McEmcommFixtures.geo_point()})

      {:ok, lv, _html} =
        conn |> log_in_user(member.user) |> live(~p"/app/operations/#{operation.id}")

      # Nothing is asked for until a location's button is pressed.

      refute has_element?(lv, "#nearest-heading")

      # With no net on the air, members are ranked by home location.
      lv |> element("#nearest-location-#{location.id}") |> render_click()
      assert has_element?(lv, "#nearest-members #nearest-member-#{home.id}")
      refute has_element?(lv, "#nearest-member-#{member.id}")
      assert has_element?(lv, "#nearest-unlocated")
      refute has_element?(lv, "#nearest-stations")

      # A net starting for the operation is picked up without a reload, and
      # only stations on it are ranked from then on.
      session =
        McEmcommFixtures.net_session_fixture(member, %{"operation_id" => operation.id})

      assert has_element?(lv, "#nearest-empty")
      refute has_element?(lv, "#nearest-members")

      far = check_in_at(session, "W2FAR", 43.4)
      near = check_in_at(session, "W2NEAR", 43.16)

      ids =
        lv
        |> element("#nearest-stations")
        |> render()
        |> LazyHTML.from_fragment()
        |> LazyHTML.query("li")
        |> LazyHTML.attribute("id")

      assert ids == ["nearest-station-#{near.id}", "nearest-station-#{far.id}"]
      assert has_element?(lv, "#nearest-nets a[href='/app/net/#{session.id}']")

      # A net that is not this operation's contributes nothing.
      other = McEmcommFixtures.net_session_fixture(McEmcommFixtures.member_fixture())
      stray = check_in_at(other, "W2STRAY", 43.157)
      refute has_element?(lv, "#nearest-station-#{stray.id}")

      # Pressing the button again closes the list.
      lv |> element("#nearest-location-#{location.id}") |> render_click()
      refute has_element?(lv, "#nearest-stations")

      lv |> element("#nearest-location-#{location.id}") |> render_click()
      assert has_element?(lv, "#nearest-station-#{near.id}")

      # The net ending brings the home-location list back.
      {:ok, _} = McEmcomm.Net.end_session(session)
      assert has_element?(lv, "#nearest-member-#{home.id}")
      refute has_element?(lv, "#nearest-stations")
    end
  end

  test "draws GPX routes on the map and lists them in text", %{conn: conn} do
    operation = McEmcommFixtures.operation_fixture()
    attachment = McEmcommFixtures.operation_attachment_fixture(operation)

    expect(StorageMock, :get_object, fn _key ->
      {:ok, McEmcommFixtures.gpx_fixture("charity_ride.gpx")}
    end)

    {:ok, %{routes: [loop_25, loop_50, _unnamed]}} = Operations.import_gpx(attachment)
    member = McEmcommFixtures.member_fixture()

    {:ok, lv, _html} =
      conn |> log_in_user(member.user) |> live(~p"/app/operations/#{operation.id}")

    assert has_element?(lv, "#operation-route-#{loop_25.id}", "25 Mile Loop")
    assert has_element?(lv, "#operation-route-#{loop_50.id}", "mi")

    routes =
      lv
      |> element("#operation-map")
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.attribute("data-routes")
      |> hd()
      |> Jason.decode!()

    assert [
             %{"name" => "25 Mile Loop", "color" => "#0072B2", "lines" => [[first | _]]},
             %{"name" => "50 Mile Loop", "color" => "#D55E00", "lines" => [_, _]},
             %{"name" => "course 3"}
           ] = routes

    # Leaflet order: latitude, then longitude.
    assert first == [43.258, -77.602]
  end

  test "an operation with no routes has no routes section", %{conn: conn} do
    operation = McEmcommFixtures.operation_fixture()
    member = McEmcommFixtures.member_fixture()

    {:ok, lv, _html} =
      conn |> log_in_user(member.user) |> live(~p"/app/operations/#{operation.id}")

    refute has_element?(lv, "#operation-routes")
    refute has_element?(lv, "#operation-locations-empty")
    assert has_element?(lv, "#operation-map[data-routes='[]']")
  end

  test "an approved member can RSVP and then change their answer", %{conn: conn} do
    member = McEmcommFixtures.member_fixture(%{call_sign: "W2RSV"})
    operation = McEmcommFixtures.operation_fixture()

    {:ok, lv, _html} =
      conn |> log_in_user(member.user) |> live(~p"/app/operations/#{operation.id}")

    html =
      lv
      |> form("#rsvp-form", operation_rsvp: %{response: "yes", note: "arriving 1400"})
      |> render_submit()

    assert html =~ "RSVP saved"
    assert has_element?(lv, "#rsvp-count-yes", "1")
    assert has_element?(lv, "#rsvp-status", "Going")
    assert has_element?(lv, "#rsvps li", "W2RSV")
    assert has_element?(lv, "#rsvps li", "arriving 1400")
    refute has_element?(lv, "#rsvps-empty")
    assert Operations.get_rsvp(operation.id, member.id).response == :yes

    lv
    |> form("#rsvp-form", operation_rsvp: %{response: "no", note: ""})
    |> render_submit()

    assert has_element?(lv, "#rsvp-count-yes", "0")
    assert has_element?(lv, "#rsvp-count-no", "1")
    assert has_element?(lv, "#rsvp-status", "Not going")
    assert [rsvp] = Operations.list_rsvps(operation.id)
    assert rsvp.response == :no
    assert rsvp.note == nil
  end

  test "a blank response is shown as a form error", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()
    operation = McEmcommFixtures.operation_fixture()

    {:ok, lv, _html} =
      conn |> log_in_user(member.user) |> live(~p"/app/operations/#{operation.id}")

    html = lv |> form("#rsvp-form", operation_rsvp: %{response: ""}) |> render_submit()

    refute html =~ "RSVP saved"
    assert html =~ "can&#39;t be blank"
    assert Operations.list_rsvps(operation.id) == []
  end

  test "RSVPs close once the operation has ended", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()
    now = DateTime.utc_now()

    operation =
      McEmcommFixtures.operation_fixture(%{
        "starts_at" => DateTime.add(now, -7200, :second),
        "ends_at" => DateTime.add(now, -3600, :second)
      })

    {:ok, lv, _html} =
      conn |> log_in_user(member.user) |> live(~p"/app/operations/#{operation.id}")

    refute has_element?(lv, "#rsvp-form")
    assert has_element?(lv, "#rsvp-closed")
    assert has_element?(lv, "button", "Mark my attendance")
  end

  test "an approved member can mark their own attendance", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()
    operation = McEmcommFixtures.operation_fixture()

    {:ok, lv, _html} =
      conn |> log_in_user(member.user) |> live(~p"/app/operations/#{operation.id}")

    html = lv |> element("button", "Mark my attendance") |> render_click()

    assert html =~ "Attendance recorded"
    assert [attendance] = Operations.list_attendance(operation.id)
    assert attendance.member_id == member.id
    assert attendance.source == :manual
  end

  test "a download event carrying a junk id is declined, not crashed on", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()
    operation = McEmcommFixtures.operation_fixture()

    {:ok, lv, _html} =
      conn |> log_in_user(member.user) |> live(~p"/app/operations/#{operation.id}")

    assert render_click(lv, "download_attachment", %{"id" => "not-an-id"}) =~
             "no longer available"
  end

  test "downloading an attachment redirects to a presigned URL", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()
    operation = McEmcommFixtures.operation_fixture()

    {:ok, attachment} =
      Operations.create_operation_attachment(%{
        operation_id: operation.id,
        key: "operation-attachments/plan.pdf",
        filename: "plan.pdf",
        content_type: "application/pdf",
        description: "Operations plan",
        uploaded_by_id: member.user_id
      })

    expect(StorageMock, :presign_download_url, fn key ->
      assert key == attachment.key
      "https://bucket.example.com/plan.pdf?signed=1"
    end)

    {:ok, lv, html} =
      conn |> log_in_user(member.user) |> live(~p"/app/operations/#{operation.id}")

    assert html =~ "Operations plan"

    assert {:error, {:redirect, %{to: "https://bucket.example.com/plan.pdf?signed=1"}}} =
             lv |> element("button", "Download") |> render_click()
  end

  describe "tactical call signs (§33)" do
    test "lists the plan and names members by it", %{conn: conn} do
      viewer = McEmcommFixtures.member_fixture()
      operation = McEmcommFixtures.operation_fixture()
      [location] = operation.locations

      planned = McEmcommFixtures.member_fixture(%{name: "Pat Planned", call_sign: "W2PLN"})

      {:ok, _} =
        McEmcomm.Members.update_profile(planned, %{qth_point: McEmcommFixtures.geo_point()})

      {:ok, assignment} =
        McEmcomm.Operations.set_tactical_call_sign(operation, planned.id, "SAG1")

      {:ok, rsvp} = McEmcomm.Operations.rsvp(operation, planned.id, %{"response" => "yes"})

      {:ok, lv, _html} =
        conn |> log_in_user(viewer.user) |> live(~p"/app/operations/#{operation.id}")

      assert has_element?(lv, "#tactical-call-signs #tactical-call-sign-#{assignment.id}", "SAG1")
      assert has_element?(lv, "#tactical-call-sign-#{assignment.id}", "Pat Planned")
      assert has_element?(lv, "#rsvp-#{rsvp.id} #rsvp-tactical-#{rsvp.id}", "SAG1")

      # With no net on the air the home-location fallback leads with it too.
      lv |> element("#nearest-location-#{location.id}") |> render_click()

      assert has_element?(
               lv,
               "#nearest-member-#{planned.id} #nearest-member-tactical-#{planned.id}",
               "SAG1"
             )

      # On the air, the station's own tactical call sign is the one shown.
      session = McEmcommFixtures.net_session_fixture(viewer, %{"operation_id" => operation.id})

      {:ok, checkin} =
        McEmcomm.Net.check_in(session, %{
          "call_sign" => "W2PLN",
          "location_ref" => "op:#{location.id}"
        })

      assert has_element?(
               lv,
               "#nearest-station-#{checkin.id} #nearest-station-tactical-#{checkin.id}",
               "SAG1"
             )
    end

    test "an operation with no plan has no tactical call signs section", %{conn: conn} do
      viewer = McEmcommFixtures.member_fixture()
      operation = McEmcommFixtures.operation_fixture()

      {:ok, lv, _html} =
        conn |> log_in_user(viewer.user) |> live(~p"/app/operations/#{operation.id}")

      refute has_element?(lv, "#tactical-call-signs")
    end
  end

  describe "recording another member's attendance" do
    setup %{conn: conn} do
      %{
        admin_conn: log_in_user(conn, McEmcommFixtures.admin_scope_fixture().user),
        member: McEmcommFixtures.member_fixture(%{name: "Blake Brown", call_sign: "W2BBB"}),
        operation: McEmcommFixtures.operation_fixture()
      }
    end

    test "an administrator records a member once", ctx do
      %{member: member, operation: operation} = ctx
      {:ok, lv, _html} = live(ctx.admin_conn, ~p"/app/operations/#{operation.id}")
      option = "#attendance-member option[value='#{member.id}']"
      assert has_element?(lv, option, "Blake Brown (W2BBB)")

      lv |> form("#attendance-form", %{member_id: member.id}) |> render_submit()

      assert [attendance] = Operations.list_attendance(operation.id)
      assert {attendance.member_id, attendance.source} == {member.id, :admin}
      assert has_element?(lv, "#attendance-#{attendance.id}", "admin")
      refute has_element?(lv, option)
    end

    test "a member is not offered it and cannot send it", %{conn: conn} = ctx do
      {:ok, lv, _html} =
        conn
        |> log_in_user(McEmcommFixtures.member_fixture().user)
        |> live(~p"/app/operations/#{ctx.operation.id}")

      refute has_element?(lv, "#attendance-form")
      render_click(lv, "record_attendance", %{"member_id" => ctx.member.id})
      assert Operations.list_attendance(ctx.operation.id) == []
    end

    test "is refused before the operation starts", ctx do
      now = DateTime.utc_now()

      upcoming =
        McEmcommFixtures.operation_fixture(%{
          "starts_at" => DateTime.add(now, 3600, :second),
          "ends_at" => DateTime.add(now, 7200, :second)
        })

      {:ok, lv, _html} = live(ctx.admin_conn, ~p"/app/operations/#{upcoming.id}")

      refute has_element?(lv, "#attendance-form")
      render_click(lv, "record_attendance", %{"member_id" => ctx.member.id})
      assert Operations.list_attendance(upcoming.id) == []
    end

    test "a missing, junk, or unapproved member is declined", ctx do
      pending = McEmcommFixtures.pending_member_fixture()
      {:ok, lv, _html} = live(ctx.admin_conn, ~p"/app/operations/#{ctx.operation.id}")

      for params <- [
            %{},
            %{"member_id" => ""},
            %{"member_id" => "x"},
            %{"member_id" => pending.id}
          ] do
        assert render_click(lv, "record_attendance", params) =~ "Choose a member."
      end

      assert Operations.list_attendance(ctx.operation.id) == []
    end
  end
end
