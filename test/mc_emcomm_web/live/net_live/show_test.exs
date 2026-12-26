defmodule McEmcommWeb.NetLive.ShowTest do
  use McEmcommWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias McEmcomm.McEmcommFixtures

  test "checking in adds to the roster and broadcasts to other viewers", %{conn: conn} do
    member = McEmcommFixtures.member_fixture(%{call_sign: "W2NCO"})
    other_member = McEmcommFixtures.member_fixture(%{call_sign: "W2OTH"})

    {:ok, _} =
      McEmcomm.Members.update_profile(other_member, %{qth_point: McEmcommFixtures.geo_point()})

    session = McEmcommFixtures.net_session_fixture(member)

    {:ok, lv, _html} = conn |> log_in_user(member.user) |> live(~p"/app/net/#{session.id}")

    other_conn = Phoenix.ConnTest.build_conn()

    {:ok, other_lv, _html} =
      other_conn |> log_in_user(other_member.user) |> live(~p"/app/net/#{session.id}")

    lv
    |> form("#checkin-form", net_checkin: %{call_sign: "w2oth", notes: "loud and clear"})
    |> render_submit()

    assert render(lv) =~ "W2OTH"
    # The matched member's QTH is snapshotted as the check-in's location.
    assert has_element?(lv, "#checkins td", "QTH")
    # The on-net map carries a marker for the operator.
    assert has_element?(lv, "#net-map[data-markers*='W2OTH']")
    # The submitter's client is told to clear the form and refocus the call sign.
    assert_push_event(lv, "checkin_saved", %{})
    # The second viewer receives the check-in over PubSub without resubmitting.
    assert render(other_lv) =~ "W2OTH"
    assert has_element?(other_lv, "#net-map[data-markers*='W2OTH']")
  end

  test "checking in with a default location snapshots its name and point", %{conn: conn} do
    member = McEmcommFixtures.member_fixture(%{call_sign: "W2NCO"})
    location = McEmcommFixtures.default_location_fixture(%{name: "NW"})
    session = McEmcommFixtures.net_session_fixture(member)

    {:ok, lv, _html} = conn |> log_in_user(member.user) |> live(~p"/app/net/#{session.id}")
    assert has_element?(lv, "#checkin-location option[value='default:#{location.id}']")

    lv
    |> form("#checkin-form", %{
      "net_checkin" => %{"call_sign" => "W2OTH"},
      "location_ref" => "default:#{location.id}"
    })
    |> render_submit()

    [checkin] = checkins_for(session.id, "W2OTH")
    assert checkin.location_name == "NW"
    assert checkin.location_point.coordinates == location.point.coordinates
    assert has_element?(lv, "#net-map[data-markers*='NW']")
  end

  describe "ids the page never offered" do
    setup %{conn: conn} do
      member = McEmcommFixtures.member_fixture(%{call_sign: "W2NCO"})
      session = McEmcommFixtures.net_session_fixture(member)
      {:ok, _checkin} = McEmcomm.Net.check_in(session, %{"call_sign" => "W2OTH"})
      {:ok, lv, _html} = conn |> log_in_user(member.user) |> live(~p"/app/net/#{session.id}")

      %{lv: lv, session: session}
    end

    @bad_ids ["abc", "", "1.5", "999999", "99999999999999999999"]

    test "editing or checking out a check-in does nothing", %{lv: lv, session: session} do
      for id <- @bad_ids do
        render_click(lv, "edit_checkin", %{"id" => id})
        refute has_element?(lv, "#edit-checkin-modal")
        render_click(lv, "check_out", %{"id" => id})
      end

      assert [%{ended_at: nil}] = checkins_for(session.id, "W2OTH")
    end

    test "assigning an operation is refused and keeps the assignment", %{
      lv: lv,
      session: session
    } do
      operation = McEmcommFixtures.operation_fixture()
      {:ok, _session} = McEmcomm.Net.assign_operation(session, operation.id)

      for id <- @bad_ids -- [""] do
        html = render_click(lv, "assign_operation", %{"operation_id" => id})
        assert html =~ "That operation is not in progress."
        assert McEmcomm.Net.get_session!(session.id).operation_id == operation.id
      end
    end

    test "assigning net control is refused and keeps the holder", %{lv: lv, session: session} do
      holder = McEmcomm.Net.get_session!(session.id).net_control_member_id

      for id <- @bad_ids do
        html = render_click(lv, "assign_net_control", %{"member-id" => id})
        assert html =~ "That member could not be found."
        assert McEmcomm.Net.get_session!(session.id).net_control_member_id == holder
      end
    end
  end

  describe "nearest to (§32)" do
    defp place(name, lat) do
      McEmcommFixtures.default_location_fixture(%{
        name: name,
        point: McEmcommFixtures.geo_point(-77.6, lat)
      })
    end

    defp check_in_at(session, call_sign, location) do
      {:ok, checkin} =
        McEmcomm.Net.check_in(session, %{
          "call_sign" => call_sign,
          "location_ref" => "default:#{location.id}"
        })

      checkin
    end

    defp nearest_order(lv) do
      lv
      |> element("#nearest-stations")
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("li")
      |> LazyHTML.attribute("id")
    end

    test "ranks the stations on the net from a chosen place and follows the net", %{conn: conn} do
      member = McEmcommFixtures.member_fixture()
      target = place("EOC", 43.0)
      near_post = place("Near Post", 43.01)
      far_post = place("Far Post", 43.3)
      session = McEmcommFixtures.net_session_fixture(member)
      far = check_in_at(session, "W2FAR", far_post)
      {:ok, _} = McEmcomm.Net.check_in(session, %{"call_sign" => "W2LOST"})

      {:ok, lv, _html} = conn |> log_in_user(member.user) |> live(~p"/app/net/#{session.id}")

      assert has_element?(lv, "#nearest-target option[value='default:#{target.id}']")
      assert has_element?(lv, "#nearest-target option[value='point']")
      refute has_element?(lv, "#nearest-stations")

      lv |> form("#nearest-form", %{"target" => "default:#{target.id}"}) |> render_change()

      assert has_element?(lv, "#nearest-heading", "EOC")
      assert has_element?(lv, "#nearest-station-#{far.id}", "W2FAR")
      assert has_element?(lv, "#nearest-station-#{far.id}", "Far Post")
      assert has_element?(lv, "#nearest-station-#{far.id}", "mi")
      assert has_element?(lv, "#nearest-unlocated", "1 station")
      # The chosen place is drawn on the net map too.
      assert has_element?(lv, "#net-map[data-markers*='Nearest to: EOC']")

      # A station checking in closer is ranked first without a reload.
      near = check_in_at(session, "W2NEAR", near_post)
      assert nearest_order(lv) == ["nearest-station-#{near.id}", "nearest-station-#{far.id}"]

      # Leaving the net takes the station off the list.
      {:ok, _} = McEmcomm.Net.check_out(near)
      assert nearest_order(lv) == ["nearest-station-#{far.id}"]
    end

    test "offers the assigned operation's locations", %{conn: conn} do
      member = McEmcommFixtures.member_fixture()
      operation = McEmcommFixtures.operation_fixture()
      [location] = operation.locations

      session =
        McEmcommFixtures.net_session_fixture(member, %{"operation_id" => operation.id})

      checkin = check_in_at(session, "W2HERE", place("Post", 43.2))

      {:ok, lv, _html} = conn |> log_in_user(member.user) |> live(~p"/app/net/#{session.id}")

      lv |> form("#nearest-form", %{"target" => "op:#{location.id}"}) |> render_change()
      assert has_element?(lv, "#nearest-station-#{checkin.id}")

      # Unassigning the operation removes the place and so the list.
      {:ok, _} = McEmcomm.Net.assign_operation(session, nil)
      refute has_element?(lv, "#nearest-target option[value='op:#{location.id}']")
      refute has_element?(lv, "#nearest-stations")
    end

    test "measures from a point clicked on the map or typed as coordinates", %{conn: conn} do
      member = McEmcommFixtures.member_fixture()
      session = McEmcommFixtures.net_session_fixture(member)
      checkin = check_in_at(session, "W2HERE", place("Post", 43.2))

      {:ok, lv, _html} = conn |> log_in_user(member.user) |> live(~p"/app/net/#{session.id}")

      refute has_element?(lv, "#nearest-map")
      lv |> form("#nearest-form", %{"target" => "point"}) |> render_change()
      assert has_element?(lv, "#nearest-map")
      refute has_element?(lv, "#nearest-stations")

      render_hook(lv, "point_selected", %{"lat" => 43.2, "lng" => -77.6})
      assert has_element?(lv, "#nearest-station-#{checkin.id}", "0.0 mi")
      assert_push_event(lv, "picker:set_point", %{id: "nearest-map", lat: 43.2})

      lv
      |> form("#nearest-map-coordinates", %{"lat" => "43.0", "lng" => "-77.6"})
      |> render_submit()

      refute has_element?(lv, "#nearest-station-#{checkin.id}", "0.0 mi")
      assert has_element?(lv, "#nearest-station-#{checkin.id}", "mi")

      lv |> form("#nearest-map-coordinates", %{"lat" => "91", "lng" => "0"}) |> render_submit()
      assert has_element?(lv, "#flash-error")
    end

    test "says so when nobody on the net has a position, and goes away when the net ends", %{
      conn: conn
    } do
      member = McEmcommFixtures.member_fixture()
      target = place("EOC", 43.0)
      session = McEmcommFixtures.net_session_fixture(member)

      {:ok, lv, _html} = conn |> log_in_user(member.user) |> live(~p"/app/net/#{session.id}")
      lv |> form("#nearest-form", %{"target" => "default:#{target.id}"}) |> render_change()
      assert has_element?(lv, "#nearest-empty")

      {:ok, _} = McEmcomm.Net.end_session(session)
      refute has_element?(lv, "#nearest-to")
    end
  end

  test "an ended net's map shows everyone who checked in", %{conn: conn} do
    member = McEmcommFixtures.member_fixture(%{call_sign: "W2NCO"})
    location = McEmcommFixtures.default_location_fixture(%{name: "NW"})
    session = McEmcommFixtures.net_session_fixture(member)

    conn = log_in_user(conn, member.user)
    {:ok, lv, _html} = live(conn, ~p"/app/net/#{session.id}")

    lv
    |> form("#checkin-form", %{
      "net_checkin" => %{"call_sign" => "W2OTH"},
      "location_ref" => "default:#{location.id}"
    })
    |> render_submit()

    # Leaving during a live net removes the marker.
    [checkin] = checkins_for(session.id, "W2OTH")
    lv |> element("#checkout-checkin-#{checkin.id}") |> render_click()
    refute has_element?(lv, "#net-map[data-markers*='W2OTH']")

    # Once the net ends, the map is the record of every check-in.
    lv |> element("button", "End net") |> render_click()
    assert has_element?(lv, "#net-map[data-markers*='W2OTH']")

    # A fresh mount of the ended net shows the same record.
    {:ok, lv, _html} = conn |> live(~p"/app/net/#{session.id}")
    assert has_element?(lv, "#net-map[data-markers*='W2OTH']")
  end

  test "operation locations are selectable only when the net has that operation", %{conn: conn} do
    member = McEmcommFixtures.member_fixture(%{call_sign: "W2NCO"})
    operation = McEmcommFixtures.operation_fixture()
    [op_location] = operation.locations

    plain_session = McEmcommFixtures.net_session_fixture(member)
    {:ok, lv, _html} = conn |> log_in_user(member.user) |> live(~p"/app/net/#{plain_session.id}")
    refute has_element?(lv, "#checkin-location option[value='op:#{op_location.id}']")

    op_session =
      McEmcommFixtures.net_session_fixture(member, %{"operation_id" => operation.id})

    {:ok, lv, _html} = conn |> log_in_user(member.user) |> live(~p"/app/net/#{op_session.id}")
    assert has_element?(lv, "#checkin-location option[value='op:#{op_location.id}']")

    lv
    |> form("#checkin-form", %{
      "net_checkin" => %{"call_sign" => "W2OTH"},
      "location_ref" => "op:#{op_location.id}"
    })
    |> render_submit()

    [checkin] = checkins_for(op_session.id, "W2OTH")
    assert checkin.location_name == op_location.name
  end

  test "the starter is shown as net control and any member can take or vacate it", %{conn: conn} do
    member = McEmcommFixtures.member_fixture(%{call_sign: "W2NCO", name: "Starter Member"})
    other_member = McEmcommFixtures.member_fixture(%{call_sign: "W2OTH", name: "Other Member"})
    session = McEmcommFixtures.net_session_fixture(member)

    {:ok, lv, _html} = conn |> log_in_user(member.user) |> live(~p"/app/net/#{session.id}")
    assert has_element?(lv, "#net-control", "Starter Member")
    # The current net control operator has no take button.
    refute has_element?(lv, "#take-net-control")

    other_conn = Phoenix.ConnTest.build_conn()

    {:ok, other_lv, _html} =
      other_conn |> log_in_user(other_member.user) |> live(~p"/app/net/#{session.id}")

    # The other viewer takes net control; both pages update over PubSub.
    other_lv |> element("#take-net-control") |> render_click()
    assert has_element?(other_lv, "#net-control", "Other Member")
    assert has_element?(lv, "#net-control", "Other Member")

    # The take button swaps sides with the role.
    refute has_element?(other_lv, "#take-net-control")
    assert has_element?(lv, "#take-net-control")

    # Vacating shows the role as vacant everywhere.
    lv |> element("#vacate-net-control") |> render_click()
    assert has_element?(lv, "#net-control", "Vacant")
    assert has_element?(other_lv, "#net-control", "Vacant")
  end

  test "net control can be reassigned through the change modal", %{conn: conn} do
    member = McEmcommFixtures.member_fixture(%{call_sign: "W2NCO"})
    other_member = McEmcommFixtures.member_fixture(%{call_sign: "W2OTH", name: "Other Member"})
    session = McEmcommFixtures.net_session_fixture(member)

    {:ok, lv, _html} = conn |> log_in_user(member.user) |> live(~p"/app/net/#{session.id}")

    lv |> element("#change-net-control") |> render_click()
    assert has_element?(lv, "#ncs-modal")

    lv |> form("#ncs-search-form", %{"call_sign" => "W2OTH"}) |> render_submit()
    assert has_element?(lv, "#ncs-results", "W2OTH")

    lv |> element("#ncs-results button", "Other Member") |> render_click()
    refute has_element?(lv, "#ncs-modal")
    assert has_element?(lv, "#net-control", "Other Member")
    assert McEmcomm.Net.get_session!(session.id).net_control_member_id == other_member.id
  end

  test "net control is vacated when its operator leaves the net", %{conn: conn} do
    member = McEmcommFixtures.member_fixture(%{call_sign: "W2NCO"})
    session = McEmcommFixtures.net_session_fixture(member)

    {:ok, lv, _html} = conn |> log_in_user(member.user) |> live(~p"/app/net/#{session.id}")

    [checkin] = checkins_for(session.id, "W2NCO")
    lv |> element("#checkout-checkin-#{checkin.id}") |> render_click()

    assert has_element?(lv, "#net-control", "Vacant")
    assert is_nil(McEmcomm.Net.get_session!(session.id).net_control_member_id)
    # The marker for the departed operator leaves the map.
    refute has_element?(lv, "#net-map[data-markers*='W2NCO']")
  end

  test "a net can be assigned to an operation from its page", %{conn: conn} do
    member = McEmcommFixtures.member_fixture(%{call_sign: "W2NCO"})
    operation = McEmcommFixtures.operation_fixture()
    session = McEmcommFixtures.net_session_fixture(member)

    {:ok, lv, _html} = conn |> log_in_user(member.user) |> live(~p"/app/net/#{session.id}")

    other_conn = Phoenix.ConnTest.build_conn()
    other_member = McEmcommFixtures.member_fixture()

    {:ok, other_lv, _html} =
      other_conn |> log_in_user(other_member.user) |> live(~p"/app/net/#{session.id}")

    lv |> element("#edit-net-operation") |> render_click()
    assert has_element?(lv, "#net-operation-form")

    lv
    |> form("#net-operation-form", %{"operation_id" => to_string(operation.id)})
    |> render_submit()

    assert has_element?(lv, "#net-operation", operation.title)
    assert McEmcomm.Net.get_session!(session.id).operation_id == operation.id
    # The other viewer sees the assignment over PubSub.
    assert has_element?(other_lv, "#net-operation", operation.title)

    # Clearing the assignment.
    lv |> element("#edit-net-operation") |> render_click()
    lv |> form("#net-operation-form", %{"operation_id" => ""}) |> render_submit()
    assert has_element?(lv, "#net-operation", "None")
    assert is_nil(McEmcomm.Net.get_session!(session.id).operation_id)
  end

  test "the operation select offers only operations in progress plus the current one",
       %{conn: conn} do
    member = McEmcommFixtures.member_fixture(%{call_sign: "W2NCO"})
    now = DateTime.utc_now()
    current = McEmcommFixtures.operation_fixture(%{"title" => "Current Op"})

    tomorrow =
      McEmcommFixtures.operation_fixture(%{
        "title" => "Tomorrow Op",
        "starts_at" => DateTime.add(now, 86_400, :second),
        "ends_at" => DateTime.add(now, 90_000, :second)
      })

    # An operation the net was assigned to while it was running, since ended.
    ended = McEmcommFixtures.operation_fixture(%{"title" => "Ended Op"})
    session = McEmcommFixtures.net_session_fixture(member, %{"operation_id" => ended.id})

    {:ok, _} =
      McEmcomm.Operations.update_operation(ended, %{
        "starts_at" => DateTime.add(now, -7200, :second),
        "ends_at" => DateTime.add(now, -3600, :second)
      })

    {:ok, lv, _html} = conn |> log_in_user(member.user) |> live(~p"/app/net/#{session.id}")
    lv |> element("#edit-net-operation") |> render_click()

    assert has_element?(lv, "#net-operation-select option[value='#{current.id}']")
    assert has_element?(lv, "#net-operation-select option[value='#{ended.id}']")
    refute has_element?(lv, "#net-operation-select option[value='#{tomorrow.id}']")

    # A stale choice (not among the offered options) is refused rather than
    # crashing the view.
    lv
    |> element("#net-operation-form")
    |> render_submit(%{"operation_id" => to_string(tomorrow.id)})

    assert render(lv) =~ "not in progress"
    assert McEmcomm.Net.get_session!(session.id).operation_id == ended.id
  end

  test "editing a check-in can change its location snapshot", %{conn: conn} do
    member = McEmcommFixtures.member_fixture(%{call_sign: "W2NCO"})
    location = McEmcommFixtures.default_location_fixture(%{name: "SE"})
    session = McEmcommFixtures.net_session_fixture(member)

    {:ok, lv, _html} = conn |> log_in_user(member.user) |> live(~p"/app/net/#{session.id}")

    [checkin] = checkins_for(session.id, "W2NCO")
    assert is_nil(checkin.location_name)

    lv |> element("#edit-checkin-#{checkin.id}") |> render_click()
    assert has_element?(lv, "#edit-checkin-location")

    lv
    |> form("#edit-checkin-form", %{
      "net_checkin" => %{"call_sign" => "W2NCO"},
      "location_ref" => "default:#{location.id}"
    })
    |> render_submit()

    [checkin] = checkins_for(session.id, "W2NCO")
    assert checkin.location_name == "SE"
    assert checkin.location_point.coordinates == location.point.coordinates
  end

  test "renaming a net via the pencil updates the name for other viewers", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()
    other_member = McEmcommFixtures.member_fixture()
    session = McEmcommFixtures.net_session_fixture(member)

    {:ok, lv, _html} = conn |> log_in_user(member.user) |> live(~p"/app/net/#{session.id}")

    other_conn = Phoenix.ConnTest.build_conn()

    {:ok, other_lv, _html} =
      other_conn |> log_in_user(other_member.user) |> live(~p"/app/net/#{session.id}")

    lv |> element("#edit-net-name") |> render_click()
    assert has_element?(lv, "#net-name-form")

    lv |> form("#net-name-form", net_session: %{name: "Severe Weather Net"}) |> render_submit()

    refute has_element?(lv, "#net-name-form")
    assert render(lv) =~ "Severe Weather Net"
    # The second viewer sees the rename over PubSub.
    assert render(other_lv) =~ "Severe Weather Net"
  end

  test "cancelling a rename keeps the current name", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()
    session = McEmcommFixtures.net_session_fixture(member)

    {:ok, lv, _html} = conn |> log_in_user(member.user) |> live(~p"/app/net/#{session.id}")

    lv |> element("#edit-net-name") |> render_click()
    lv |> element("button", "Cancel") |> render_click()

    refute has_element?(lv, "#net-name-form")
    assert render(lv) =~ session.name
  end

  test "ending a net removes the check-in form", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()
    session = McEmcommFixtures.net_session_fixture(member)

    {:ok, lv, html} = conn |> log_in_user(member.user) |> live(~p"/app/net/#{session.id}")
    assert html =~ "checkin-form"

    html = lv |> element("button", "End net") |> render_click()
    refute html =~ "checkin-form"
  end

  test "editing a check-in corrects it for other viewers and re-links the member", %{conn: conn} do
    member = McEmcommFixtures.member_fixture(%{call_sign: "W2NCO"})
    other_member = McEmcommFixtures.member_fixture(%{call_sign: "W2OTH"})
    session = McEmcommFixtures.net_session_fixture(member)

    {:ok, lv, _html} = conn |> log_in_user(member.user) |> live(~p"/app/net/#{session.id}")

    other_conn = Phoenix.ConnTest.build_conn()

    {:ok, other_lv, _html} =
      other_conn |> log_in_user(other_member.user) |> live(~p"/app/net/#{session.id}")

    # Mistyped call sign, matching no member.
    lv |> form("#checkin-form", net_checkin: %{call_sign: "W2OTX"}) |> render_submit()

    [checkin] = checkins_for(session.id, "W2OTX")
    assert is_nil(checkin.member_id)

    lv |> element("#edit-checkin-#{checkin.id}") |> render_click()
    assert has_element?(lv, "#edit-checkin-form")

    lv
    |> form("#edit-checkin-form", net_checkin: %{call_sign: "w2oth", notes: "corrected"})
    |> render_submit()

    refute has_element?(lv, "#edit-checkin-form")
    assert render(lv) =~ "W2OTH"
    assert render(lv) =~ "corrected"
    # The correction re-links the member record by call sign.
    [checkin] = checkins_for(session.id, "W2OTH")
    assert checkin.member_id == other_member.id
    # The second viewer receives the correction over PubSub.
    assert render(other_lv) =~ "W2OTH"
  end

  test "clicking the modal backdrop cancels the check-in edit", %{conn: conn} do
    member = McEmcommFixtures.member_fixture(%{call_sign: "W2NCO"})
    session = McEmcommFixtures.net_session_fixture(member)

    {:ok, lv, _html} = conn |> log_in_user(member.user) |> live(~p"/app/net/#{session.id}")

    [checkin] = checkins_for(session.id, "W2NCO")
    lv |> element("#edit-checkin-#{checkin.id}") |> render_click()
    assert has_element?(lv, "#edit-checkin-modal")

    lv |> element("#edit-checkin-modal .modal-backdrop") |> render_click()
    refute has_element?(lv, "#edit-checkin-modal")
  end

  test "leaving logs an end time and checking back in adds a new roster entry", %{conn: conn} do
    member = McEmcommFixtures.member_fixture(%{call_sign: "W2NCO"})
    session = McEmcommFixtures.net_session_fixture(member)

    {:ok, lv, _html} = conn |> log_in_user(member.user) |> live(~p"/app/net/#{session.id}")

    lv |> form("#checkin-form", net_checkin: %{call_sign: "W2OTH"}) |> render_submit()

    [checkin] = checkins_for(session.id, "W2OTH")
    lv |> element("#checkout-checkin-#{checkin.id}") |> render_click()

    [checkin] = checkins_for(session.id, "W2OTH")
    assert checkin.ended_at
    # The ended check-in no longer offers a leave button.
    refute has_element?(lv, "#checkout-checkin-#{checkin.id}")

    # Coming back later is a fresh check-in; the earlier stint stays logged.
    lv |> form("#checkin-form", net_checkin: %{call_sign: "W2OTH"}) |> render_submit()

    checkins = checkins_for(session.id, "W2OTH")
    assert length(checkins) == 2
    assert has_element?(lv, "#checkin-row-#{checkin.id}")
    [returned] = Enum.reject(checkins, &(&1.id == checkin.id))
    assert is_nil(returned.ended_at)
    assert has_element?(lv, "#checkout-checkin-#{returned.id}")
  end

  test "ending the net ends every open check-in", %{conn: conn} do
    member = McEmcommFixtures.member_fixture(%{call_sign: "W2NCO"})
    other_member = McEmcommFixtures.member_fixture(%{call_sign: "W2OTH"})
    session = McEmcommFixtures.net_session_fixture(member)

    {:ok, lv, _html} = conn |> log_in_user(member.user) |> live(~p"/app/net/#{session.id}")

    other_conn = Phoenix.ConnTest.build_conn()

    {:ok, other_lv, _html} =
      other_conn |> log_in_user(other_member.user) |> live(~p"/app/net/#{session.id}")

    lv |> form("#checkin-form", net_checkin: %{call_sign: "W2NCO"}) |> render_submit()
    lv |> form("#checkin-form", net_checkin: %{call_sign: "W2OTH"}) |> render_submit()

    lv |> element("button", "End net") |> render_click()

    reloaded = McEmcomm.Net.get_session!(session.id)
    assert reloaded.ended_at

    for checkin <- reloaded.checkins do
      assert DateTime.compare(checkin.ended_at, reloaded.ended_at) == :eq
    end

    # Other viewers see the ended net without any leave buttons left.
    refute has_element?(other_lv, "#checkin-form")
    refute render(other_lv) =~ "checkout-checkin-"
  end

  defp checkins_for(session_id, call_sign) do
    for c <- McEmcomm.Net.get_session!(session_id).checkins, c.call_sign == call_sign, do: c
  end

  describe "tactical call signs (§33)" do
    setup %{conn: conn} do
      member = McEmcommFixtures.member_fixture(%{call_sign: "W2NCO"})
      session = McEmcommFixtures.net_session_fixture(member)
      %{conn: log_in_user(conn, member.user), session: session}
    end

    test "a check-in given one leads with it in the roster, on the map, and nearest", %{
      conn: conn,
      session: session
    } do
      location = McEmcommFixtures.default_location_fixture(%{name: "NW"})
      {:ok, lv, _html} = live(conn, ~p"/app/net/#{session.id}")

      lv
      |> form("#checkin-form", %{
        "net_checkin" => %{"call_sign" => "W2OTH", "tactical_call_sign" => "SAG1"},
        "location_ref" => "default:#{location.id}"
      })
      |> render_submit()

      [checkin] = checkins_for(session.id, "W2OTH")
      assert checkin.tactical_call_sign == "SAG1"

      assert has_element?(
               lv,
               "#checkin-row-#{checkin.id} #checkin-tactical-#{checkin.id}",
               "SAG1"
             )

      assert has_element?(lv, "#checkin-row-#{checkin.id}", "W2OTH")
      assert has_element?(lv, "#net-map[data-markers*='SAG1 (W2OTH)']")

      lv |> form("#nearest-form", %{"target" => "default:#{location.id}"}) |> render_change()

      assert has_element?(
               lv,
               "#nearest-station-#{checkin.id} #nearest-station-tactical-#{checkin.id}",
               "SAG1"
             )

      assert has_element?(lv, "#nearest-station-#{checkin.id}", "W2OTH")
    end

    test "a name already on the air is refused with a form error", %{conn: conn, session: session} do
      {:ok, _} =
        McEmcomm.Net.check_in(session, %{"call_sign" => "W2ONE", "tactical_call_sign" => "SAG1"})

      {:ok, lv, _html} = live(conn, ~p"/app/net/#{session.id}")

      lv
      |> form("#checkin-form",
        net_checkin: %{call_sign: "W2TWO", tactical_call_sign: "SAG1"}
      )
      |> render_submit()

      assert has_element?(lv, "#checkin-form", "is already in use on this net by W2ONE")
      assert checkins_for(session.id, "W2TWO") == []
    end

    test "editing a check-in assigns and clears the name for every viewer", %{
      conn: conn,
      session: session
    } do
      {:ok, checkin} = McEmcomm.Net.check_in(session, %{"call_sign" => "W2OTH"})
      {:ok, lv, _html} = live(conn, ~p"/app/net/#{session.id}")
      refute has_element?(lv, "#checkin-tactical-#{checkin.id}")

      lv |> element("#edit-checkin-#{checkin.id}") |> render_click()

      lv
      |> form("#edit-checkin-form", net_checkin: %{tactical_call_sign: "Rest Stop 2"})
      |> render_submit()

      assert has_element?(lv, "#checkin-tactical-#{checkin.id}", "Rest Stop 2")

      lv |> element("#edit-checkin-#{checkin.id}") |> render_click()
      assert has_element?(lv, "#edit-checkin-tactical[value='Rest Stop 2']")

      lv
      |> form("#edit-checkin-form", net_checkin: %{tactical_call_sign: ""})
      |> render_submit()

      refute has_element?(lv, "#checkin-tactical-#{checkin.id}")
    end
  end

  describe "who a guest's call sign is licensed to" do
    setup %{conn: conn} do
      member = McEmcommFixtures.member_fixture(%{call_sign: "W2NCO"})
      session = McEmcommFixtures.net_session_fixture(member)

      %{conn: log_in_user(conn, member.user), session: session}
    end

    test "is shown after the check-in is saved, with no address", %{conn: conn, session: session} do
      Mox.stub(McEmcomm.CallsignMock, :fetch, fn :callook, "W9NAA" ->
        {:ok, McEmcomm.CallsignFixtures.callook_person()}
      end)

      {:ok, lv, _html} = live(conn, ~p"/app/net/#{session.id}")

      lv |> form("#checkin-form", net_checkin: %{call_sign: "w9naa/p"}) |> render_submit()
      html = render_async(lv)

      [checkin] = checkins_for(session.id, "W9NAA/P")
      assert has_element?(lv, "#checkin-license-#{checkin.id}", "Jordan Q McSample")
      refute html =~ "EXAMPLE ST"
    end

    test "says so when expired, unknown, or unchecked", %{conn: conn, session: session} do
      Mox.stub(McEmcomm.CallsignMock, :fetch, fn
        :callook, "W9NAB" ->
          expired = %{"otherInfo" => %{"expiryDate" => "01/02/2020"}}
          {:ok, McEmcomm.CallsignFixtures.callook_person(expired)}

        :callook, "W9NAC" ->
          {:ok, %{"status" => "INVALID"}}

        _service, _call_sign ->
          {:error, :unreachable}
      end)

      [expired, unknown, unchecked] =
        for call_sign <- ~w(W9NAB W9NAC W9NAD) do
          {:ok, checkin} = McEmcomm.Net.check_in(session, %{"call_sign" => call_sign})
          checkin
        end

      {:ok, lv, _html} = live(conn, ~p"/app/net/#{session.id}")
      render_async(lv)

      assert has_element?(lv, "#checkin-license-#{expired.id}", "License expired 2020-01-02")
      assert has_element?(lv, "#checkin-license-#{unknown.id}", "Not in license records")
      assert has_element?(lv, "#checkin-license-#{unchecked.id}", "License not checked")
    end

    test "goes once the net ends, and is not looked up again", %{conn: conn, session: session} do
      Mox.expect(McEmcomm.CallsignMock, :fetch, fn :callook, "W9NAE" ->
        {:ok, McEmcomm.CallsignFixtures.callook_person()}
      end)

      {:ok, checkin} = McEmcomm.Net.check_in(session, %{"call_sign" => "W9NAE"})
      {:ok, lv, _html} = live(conn, ~p"/app/net/#{session.id}")
      render_async(lv)
      assert has_element?(lv, "#checkin-license-#{checkin.id}")

      {:ok, _ended} = McEmcomm.Net.end_session(session)
      refute has_element?(lv, "#checkin-license-#{checkin.id}")

      Mox.stub(McEmcomm.CallsignMock, :fetch, fn _, call_sign ->
        flunk("looked up #{call_sign}")
      end)

      {:ok, ended_lv, _html} = live(conn, ~p"/app/net/#{session.id}")

      ended_lv
      |> element("#edit-checkin-#{checkin.id}")
      |> render_click()

      ended_lv
      |> form("#edit-checkin-form", net_checkin: %{call_sign: "W9NAF"})
      |> render_submit()

      render_async(ended_lv)
      refute has_element?(ended_lv, "#checkin-license-#{checkin.id}")
    end

    test "is not looked up for a member", %{conn: conn, session: session} do
      Mox.stub(McEmcomm.CallsignMock, :fetch, fn _, call_sign ->
        flunk("looked up #{call_sign}")
      end)

      {:ok, checkin} = McEmcomm.Net.check_in(session, %{"call_sign" => "W2NCO"})
      {:ok, lv, _html} = live(conn, ~p"/app/net/#{session.id}")
      render_async(lv)

      refute has_element?(lv, "#checkin-license-#{checkin.id}")
    end
  end
end
