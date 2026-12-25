defmodule McEmcommWeb.AdminLive.OperationIndexTest do
  use McEmcommWeb.ConnCase, async: true

  import Mox
  import Phoenix.LiveViewTest

  alias McEmcomm.McEmcommFixtures
  alias McEmcomm.Operations
  alias McEmcomm.StorageMock

  setup :verify_on_exit!

  setup %{conn: conn} do
    scope = McEmcommFixtures.admin_scope_fixture()
    %{conn: log_in_user(conn, scope.user)}
  end

  test "lists operations", %{conn: conn} do
    McEmcommFixtures.operation_fixture(%{"title" => "Field Day"})
    {:ok, _lv, html} = live(conn, ~p"/admin/operations")
    assert html =~ "Field Day"
  end

  test "creating a new operation", %{conn: conn} do
    {:ok, lv, _html} = live(conn, ~p"/admin/operations/new")

    {:ok, edit_lv, html} =
      lv
      |> form("#operation-form",
        operation: %{
          title: "New Operation",
          starts_at: "2026-09-01T10:00",
          ends_at: "2026-09-01T14:00",
          visibility: "public"
        }
      )
      |> render_submit()
      |> follow_redirect(conn)

    assert html =~ "Operation created"
    assert has_element?(edit_lv, "#operation-form")
    assert Enum.any?(Operations.list_operations(), &(&1.title == "New Operation"))
  end

  test "adding a location from typed coordinates", %{conn: conn} do
    operation = McEmcommFixtures.operation_fixture(%{"title" => "Typed Site"}, %{"name" => "HQ"})
    {:ok, lv, _html} = live(conn, ~p"/admin/operations/#{operation.id}/edit")

    lv
    |> form("#location-map-coordinates", %{"lat" => "43.2", "lng" => "-77.5"})
    |> render_submit()

    assert_push_event(lv, "picker:set_point", %{id: "location-map", lat: 43.2, lng: -77.5})
    assert has_element?(lv, "#location-pending-point", "43.2")

    lv
    |> form("#location-form", operation_location: %{name: "Typed", geofence_radius_m: 100})
    |> render_submit()

    typed = Enum.find(Operations.get_operation!(operation.id).locations, &(&1.name == "Typed"))
    assert typed.point.coordinates == {-77.5, 43.2}
  end

  test "operations are reachable by a link as well as a row click", %{conn: conn} do
    operation = McEmcommFixtures.operation_fixture(%{"title" => "Field Day"})
    {:ok, lv, _html} = live(conn, ~p"/admin/operations")

    assert has_element?(
             lv,
             "#operations a[href='/admin/operations/#{operation.id}/edit']",
             "Field Day"
           )
  end

  test "adding and removing a location via the map picker", %{conn: conn} do
    operation = McEmcommFixtures.operation_fixture(%{"title" => "Multi Site"}, %{"name" => "HQ"})
    {:ok, lv, _html} = live(conn, ~p"/admin/operations/#{operation.id}/edit")

    render_hook(lv, "point_selected", %{"lat" => 43.2, "lng" => -77.5})

    html =
      lv
      |> form("#location-form",
        operation_location: %{name: "Repeater Site", geofence_radius_m: 250}
      )
      |> render_submit()

    assert html =~ "Repeater Site"
    reloaded = Operations.get_operation!(operation.id)
    assert Enum.count(reloaded.locations) == 2

    new_location = Enum.find(reloaded.locations, &(&1.name == "Repeater Site"))

    html =
      lv
      |> element("button[phx-value-id='#{new_location.id}']", "Remove")
      |> render_click()

    refute html =~ "Repeater Site"
    assert Enum.count(Operations.get_operation!(operation.id).locations) == 1
  end

  test "the location form is emptied after a location is added", %{conn: conn} do
    operation = McEmcommFixtures.operation_fixture()
    {:ok, lv, _html} = live(conn, ~p"/admin/operations/#{operation.id}/edit")

    render_hook(lv, "point_selected", %{"lat" => 43.2, "lng" => -77.5})

    form =
      form(lv, "#location-form",
        operation_location: %{name: "Start/Finish", geofence_radius_m: 250}
      )

    # The server has to know what was typed, or emptying it changes nothing and
    # the browser keeps the old name.
    render_change(form)
    assert has_element?(lv, "#operation_location_name[value='Start/Finish']")
    assert has_element?(lv, "#operation_location_geofence_radius_m[value='250']")

    render_submit(form)
    assert has_element?(lv, "strong", "Start/Finish")
    refute has_element?(lv, "#operation_location_name[value='Start/Finish']")
    assert has_element?(lv, "#operation_location_geofence_radius_m[value='500']")
  end

  test "a location name the operation already has is refused on the name field", %{conn: conn} do
    operation = McEmcommFixtures.operation_fixture(%{"title" => "Multi Site"}, %{"name" => "HQ"})
    {:ok, lv, _html} = live(conn, ~p"/admin/operations/#{operation.id}/edit")

    render_hook(lv, "point_selected", %{"lat" => 43.2, "lng" => -77.5})

    lv
    |> form("#location-form", operation_location: %{name: "HQ", geofence_radius_m: 250})
    |> render_submit()

    assert has_element?(lv, "#location-form", "is already used on this operation")
    assert has_element?(lv, "#operation_location_name[value='HQ']")
    assert has_element?(lv, "#operation_location_geofence_radius_m[value='250']")
    assert [%{name: "HQ"}] = Operations.get_operation!(operation.id).locations
  end

  test "a single location added with a blank name defaults to Primary Site", %{conn: conn} do
    creator = McEmcomm.AccountsFixtures.user_fixture()

    {:ok, operation} =
      Operations.create_operation(%{
        "title" => "Single Site",
        "starts_at" => DateTime.utc_now(),
        "ends_at" => DateTime.add(DateTime.utc_now(), 3600, :second),
        "visibility" => "members",
        "created_by_id" => creator.id
      })

    {:ok, lv, _html} = live(conn, ~p"/admin/operations/#{operation.id}/edit")

    render_hook(lv, "point_selected", %{"lat" => 43.2, "lng" => -77.5})

    lv
    |> form("#location-form", operation_location: %{name: "", geofence_radius_m: 500})
    |> render_submit()

    assert [%{name: "Primary Site"}] = Operations.get_operation!(operation.id).locations
  end

  test "uploading an attachment with a description", %{conn: conn} do
    operation = McEmcommFixtures.operation_fixture()
    {:ok, lv, _html} = live(conn, ~p"/admin/operations/#{operation.id}/edit")

    expect(StorageMock, :presign_upload, fn key, "text/plain" ->
      %{url: "https://bucket.example.com/upload", fields: %{"key" => key}}
    end)

    file =
      file_input(lv, "#attachment-form", :attachment, [
        %{name: "plan.txt", content: "the plan", type: "text/plain"}
      ])

    render_upload(file, "plan.txt")

    html =
      lv
      |> element("#attachment-form")
      |> render_submit(%{description: "Operations plan"})

    assert html =~ "Operations plan"
    assert html =~ "plan.txt"
  end

  test "the description is kept until the attachment is uploaded, then emptied", %{conn: conn} do
    operation = McEmcommFixtures.operation_fixture()
    {:ok, lv, _html} = live(conn, ~p"/admin/operations/#{operation.id}/edit")
    filled = "#attachment-description[value='Event plan']"

    expect(StorageMock, :presign_upload, fn key, "text/plain" ->
      %{url: "https://bucket.example.com/upload", fields: %{"key" => key}}
    end)

    # The browser is only told to empty a field that the server rendered filled.
    lv |> element("#attachment-form") |> render_change(%{description: "Event plan"})
    assert has_element?(lv, filled)

    lv |> element("#attachment-form") |> render_submit(%{description: "Event plan"})
    assert has_element?(lv, "#flash-group", "Choose a file first.")
    assert has_element?(lv, filled)

    lv
    |> file_input("#attachment-form", :attachment, [
      %{name: "plan.txt", content: "the plan", type: "text/plain"}
    ])
    |> render_upload("plan.txt")

    lv |> element("#attachment-form") |> render_submit(%{description: "Event plan"})

    assert [%{description: "Event plan"}] = Operations.get_operation!(operation.id).attachments
    refute has_element?(lv, filled)
  end

  describe "GPX attachments (§31)" do
    defp upload_gpx(lv, filename, type \\ "application/gpx+xml") do
      file =
        file_input(lv, "#attachment-form", :attachment, [
          %{name: filename, content: "uploaded straight to the bucket", type: type}
        ])

      render_upload(file, filename)
      lv |> element("#attachment-form") |> render_submit(%{description: "Course"})
    end

    test "uploading one draws its routes and offers its waypoints", %{conn: conn} do
      operation = McEmcommFixtures.operation_fixture()
      {:ok, lv, _html} = live(conn, ~p"/admin/operations/#{operation.id}/edit")

      assert has_element?(lv, "#attachment-gpx-note")
      assert has_element?(lv, "#operation-routes-empty")
      refute has_element?(lv, "#waypoint-import-form")

      # A browser that does not know `.gpx` reports no type at all.
      expect(StorageMock, :presign_upload, fn key, "application/gpx+xml" ->
        %{url: "https://bucket.example.com/upload", fields: %{"key" => key}}
      end)

      expect(StorageMock, :get_object, fn "operation-attachments/" <> _ ->
        {:ok, McEmcommFixtures.gpx_fixture("charity_ride.gpx")}
      end)

      upload_gpx(lv, "charity.gpx", "")

      operation = Operations.get_operation!(operation.id)

      assert [%{filename: "charity.gpx", content_type: "application/gpx+xml"} = attachment] =
               operation.attachments

      assert [loop_25, _loop_50, _unnamed] = operation.routes
      assert has_element?(lv, "#operation-route-#{loop_25.id}", "25 Mile Loop")
      assert has_element?(lv, "#operation-route-#{loop_25.id}", "from charity.gpx")
      assert has_element?(lv, "#read-gpx-#{attachment.id}")
      refute has_element?(lv, "#operation-routes-empty")

      # Waypoints are offered, all selected, and nothing is a location yet.
      assert has_element?(lv, "#waypoint-import-form", "Waypoints in charity.gpx")
      assert has_element?(lv, "#waypoint-0", "Start / Finish")
      assert has_element?(lv, "#waypoint-0", "Registration tent & net control")
      assert has_element?(lv, "#waypoint-0-checkbox[checked]")
      assert has_element?(lv, "#waypoint-2", "Waypoint 3")
      assert [%{name: "Primary Site"}] = operation.locations

      # Choosing only the rest stop adds only the rest stop.
      lv
      |> form("#waypoint-import-form")
      |> render_submit(%{"waypoints" => ["", "1"], "geofence_radius_m" => "200"})

      assert [_primary, rest_stop] = Operations.get_operation!(operation.id).locations
      assert {rest_stop.name, rest_stop.geofence_radius_m} == {"Rest Stop 1", 200}
      refute has_element?(lv, "#waypoint-import-form")
    end

    test "the selection is kept on the server and a taken name cannot be chosen", %{conn: conn} do
      operation = McEmcommFixtures.operation_fixture(%{}, %{"name" => "Rest Stop 1"})
      attachment = McEmcommFixtures.operation_attachment_fixture(operation)
      {:ok, lv, _html} = live(conn, ~p"/admin/operations/#{operation.id}/edit")

      expect(StorageMock, :get_object, fn _key ->
        {:ok, McEmcommFixtures.gpx_fixture("charity_ride.gpx")}
      end)

      lv |> element("#read-gpx-#{attachment.id}") |> render_click()

      assert has_element?(lv, "#waypoint-1-taken")
      assert has_element?(lv, "#waypoint-1-checkbox[disabled]")
      refute has_element?(lv, "#waypoint-1-checkbox[checked]")

      lv |> element("#waypoints-select-none") |> render_click()
      refute has_element?(lv, "#waypoint-0-checkbox[checked]")

      # Submitting nothing is refused rather than silently closing the list.
      lv |> form("#waypoint-import-form") |> render_submit(%{"waypoints" => [""]})
      assert has_element?(lv, "#waypoint-import-form")

      lv |> form("#waypoint-import-form") |> render_change(%{"waypoints" => ["", "2"]})
      assert has_element?(lv, "#waypoint-2-checkbox[checked]")
      refute has_element?(lv, "#waypoint-0-checkbox[checked]")

      lv |> element("#waypoints-select-all") |> render_click()
      assert has_element?(lv, "#waypoint-0-checkbox[checked]")

      # A bad radius keeps the list; a forged index for the taken name is skipped.
      lv
      |> form("#waypoint-import-form")
      |> render_submit(%{"waypoints" => ["0", "1", "junk"], "geofence_radius_m" => "0"})

      assert has_element?(lv, "#waypoint-import-form")
      assert [_one] = Operations.get_operation!(operation.id).locations

      lv
      |> form("#waypoint-import-form")
      |> render_submit(%{"waypoints" => ["0", "1", "junk"], "geofence_radius_m" => "300"})

      assert ["Rest Stop 1", "Start / Finish"] =
               Operations.get_operation!(operation.id).locations |> Enum.map(& &1.name)

      refute has_element?(lv, "#waypoint-import-form")
    end

    test "the waypoint list can be dismissed, and goes with its attachment", %{conn: conn} do
      operation = McEmcommFixtures.operation_fixture()
      attachment = McEmcommFixtures.operation_attachment_fixture(operation)
      {:ok, lv, _html} = live(conn, ~p"/admin/operations/#{operation.id}/edit")

      stub(StorageMock, :get_object, fn _key ->
        {:ok, McEmcommFixtures.gpx_fixture("charity_ride.gpx")}
      end)

      lv |> element("#read-gpx-#{attachment.id}") |> render_click()
      lv |> element("#waypoint-import-dismiss") |> render_click()
      refute has_element?(lv, "#waypoint-import-form")
      assert [_, _, _] = Operations.get_operation!(operation.id).routes

      lv |> element("#read-gpx-#{attachment.id}") |> render_click()
      assert has_element?(lv, "#waypoint-import-form")

      render_click(lv, "delete_attachment", %{"id" => attachment.id})
      refute has_element?(lv, "#waypoint-import-form")
      assert has_element?(lv, "#operation-routes-empty")
      assert Operations.get_operation!(operation.id).routes == []
    end

    test "a file with routes only offers no waypoints", %{conn: conn} do
      operation = McEmcommFixtures.operation_fixture()
      attachment = McEmcommFixtures.operation_attachment_fixture(operation)
      {:ok, lv, _html} = live(conn, ~p"/admin/operations/#{operation.id}/edit")

      expect(StorageMock, :get_object, fn _key ->
        {:ok, McEmcommFixtures.gpx_fixture("rochester_road_cycling.gpx")}
      end)

      lv |> element("#read-gpx-#{attachment.id}") |> render_click()

      assert [route] = Operations.get_operation!(operation.id).routes
      assert has_element?(lv, "#operation-route-#{route.id}", "Rochester Road Cycling")
      refute has_element?(lv, "#waypoint-import-form")
    end

    test "a .gpx file that is not GPX, or cannot be fetched, stays a plain attachment",
         %{conn: conn} do
      operation = McEmcommFixtures.operation_fixture()
      {:ok, lv, _html} = live(conn, ~p"/admin/operations/#{operation.id}/edit")

      expect(StorageMock, :presign_upload, fn key, _type ->
        %{url: "https://bucket.example.com/upload", fields: %{"key" => key}}
      end)

      expect(StorageMock, :get_object, fn _key -> {:ok, "<html>an error page</html>"} end)
      upload_gpx(lv, "broken.gpx")

      assert [attachment] = Operations.get_operation!(operation.id).attachments
      assert has_element?(lv, "#read-gpx-#{attachment.id}")
      assert has_element?(lv, "#operation-routes-empty")

      expect(StorageMock, :get_object, fn _key -> {:error, {:http_status, 503}} end)
      lv |> element("#read-gpx-#{attachment.id}") |> render_click()
      assert has_element?(lv, "#operation-routes-empty")

      expect(StorageMock, :get_object, fn _key -> {:ok, "<gpx/>"} end)
      lv |> element("#read-gpx-#{attachment.id}") |> render_click()
      assert has_element?(lv, "#operation-routes-empty")

      assert render_click(lv, "read_gpx", %{"id" => "not-an-id"}) =~ "no longer available"
    end

    test "other files are never read", %{conn: conn} do
      operation = McEmcommFixtures.operation_fixture()

      attachment =
        McEmcommFixtures.operation_attachment_fixture(operation, %{filename: "plan.pdf"})

      {:ok, lv, _html} = live(conn, ~p"/admin/operations/#{operation.id}/edit")
      refute has_element?(lv, "#read-gpx-#{attachment.id}")
    end
  end

  test "copying an operation prefills the new form and carries over locations and attachments",
       %{conn: conn} do
    source =
      McEmcommFixtures.operation_fixture(
        %{"title" => "Field Day", "description" => "Annual", "visibility" => "public"},
        %{"name" => "HQ"}
      )

    {:ok, _} =
      Operations.create_operation_attachment(%{
        operation_id: source.id,
        key: "operation-attachments/original.txt",
        filename: "plan.txt",
        content_type: "text/plain",
        description: "Operations plan",
        uploaded_by_id: source.created_by_id
      })

    {:ok, index_lv, _html} = live(conn, ~p"/admin/operations")

    {:ok, lv, _html} =
      index_lv
      |> element("#copy-operation-#{source.id}")
      |> render_click()
      |> follow_redirect(conn, ~p"/admin/operations/#{source.id}/copy")

    assert has_element?(lv, "#copy-source-note", "Field Day")
    assert has_element?(lv, "#operation-form input[name='operation[title]'][value='Field Day']")
    assert has_element?(lv, "#operation-form input[name='operation[starts_at]']:not([value])")
    assert has_element?(lv, "#operation-form input[name='operation[ends_at]']:not([value])")
    assert has_element?(lv, "#copy-locations", "HQ")
    assert has_element?(lv, "#copy-attachments", "plan.txt")

    expect(StorageMock, :copy_object, fn "operation-attachments/original.txt", _new_key ->
      :ok
    end)

    {:ok, edit_lv, html} =
      lv
      |> form("#operation-form",
        operation: %{
          title: "Field Day 2027",
          starts_at: "2027-06-26T14:00",
          ends_at: "2027-06-27T14:00"
        }
      )
      |> render_submit()
      |> follow_redirect(conn)

    assert html =~ "Operation created"
    assert has_element?(edit_lv, "#operation-form")

    copy = Enum.find(Operations.list_operations(), &(&1.title == "Field Day 2027"))
    copy = Operations.get_operation!(copy.id)
    assert copy.visibility == :public
    assert copy.description == "Annual"
    assert [%{name: "HQ"}] = copy.locations

    assert [%{filename: "plan.txt", description: "Operations plan"} = attachment] =
             copy.attachments

    assert attachment.key != "operation-attachments/original.txt"
    assert Enum.count(Operations.get_operation!(source.id).attachments) == 1
  end

  test "the copy form requires a new window", %{conn: conn} do
    source = McEmcommFixtures.operation_fixture(%{"title" => "Field Day"})
    {:ok, lv, _html} = live(conn, ~p"/admin/operations/#{source.id}/copy")

    html =
      lv
      |> form("#operation-form", operation: %{title: "Field Day again"})
      |> render_submit()

    assert html =~ "can&#39;t be blank"
    assert Enum.count(Operations.list_operations()) == 1
  end

  test "the edit page links to the copy form", %{conn: conn} do
    operation = McEmcommFixtures.operation_fixture()
    {:ok, lv, _html} = live(conn, ~p"/admin/operations/#{operation.id}/edit")
    assert has_element?(lv, "#copy-operation[href='/admin/operations/#{operation.id}/copy']")
  end

  test "deleting an operation", %{conn: conn} do
    operation = McEmcommFixtures.operation_fixture(%{"title" => "To Delete"})
    {:ok, lv, _html} = live(conn, ~p"/admin/operations")

    lv |> element("button[phx-value-id='#{operation.id}']", "Delete") |> render_click()

    refute Enum.any?(Operations.list_operations(), &(&1.id == operation.id))
  end

  describe "tactical call signs (§33)" do
    test "the form keeps what was typed until it is saved, then is emptied", %{conn: conn} do
      operation = McEmcommFixtures.operation_fixture()
      member = McEmcommFixtures.member_fixture(%{call_sign: "W2TAC"})
      {:ok, lv, _html} = live(conn, ~p"/admin/operations/#{operation.id}/edit")

      form =
        form(lv, "#tactical-form", %{
          "member_id" => member.id,
          "operation_tactical_call_sign" => %{"tactical_call_sign" => "SAG1"}
        })

      # The browser is only told to empty a field that the server rendered filled.
      render_change(form)
      assert has_element?(lv, "#tactical-call-sign[value='SAG1']")
      assert has_element?(lv, "#tactical-member option[value='#{member.id}'][selected]")

      render_submit(form)
      assert has_element?(lv, "#tactical-call-signs", "SAG1")
      refute has_element?(lv, "#tactical-call-sign[value='SAG1']")
      refute has_element?(lv, "#tactical-member option[value='#{member.id}'][selected]")
    end

    test "assigning, replacing, and removing a member's tactical call sign", %{conn: conn} do
      operation = McEmcommFixtures.operation_fixture()
      member = McEmcommFixtures.member_fixture(%{call_sign: "W2TAC", name: "Pat Tactical"})
      other = McEmcommFixtures.member_fixture(%{call_sign: "W2OTH"})

      {:ok, lv, _html} = live(conn, ~p"/admin/operations/#{operation.id}/edit")
      assert has_element?(lv, "#tactical-call-signs-empty")
      assert has_element?(lv, "#tactical-member option[value='#{member.id}']", "W2TAC")

      assign = fn member_id, tactical ->
        lv
        |> form("#tactical-form", %{
          "member_id" => member_id,
          "operation_tactical_call_sign" => %{"tactical_call_sign" => tactical}
        })
        |> render_submit()
      end

      assign.(member.id, "SAG1")

      assert [%{id: id, tactical_call_sign: "SAG1"}] =
               Operations.list_tactical_call_signs(operation.id)

      assert has_element?(lv, "#tactical-call-sign-#{id}", "SAG1")
      assert has_element?(lv, "#tactical-call-sign-#{id}", "Pat Tactical")
      refute has_element?(lv, "#tactical-call-signs-empty")

      # One member per tactical call sign: the second is told, and nothing changes.
      assign.(other.id, "sag1")
      assert has_element?(lv, "#tactical-form", "is already assigned on this operation")
      assert [_only] = Operations.list_tactical_call_signs(operation.id)

      # Assigning the same member again replaces theirs.
      assign.(member.id, "SAG2")
      assert has_element?(lv, "#tactical-call-sign-#{id}", "SAG2")

      lv |> element("#remove-tactical-#{id}") |> render_click()
      assert has_element?(lv, "#tactical-call-signs-empty")
      assert Operations.list_tactical_call_signs(operation.id) == []
    end
  end
end
