defmodule McEmcomm.OperationsTest do
  use McEmcomm.DataCase, async: true

  import Mox

  alias McEmcomm.AccountsFixtures
  alias McEmcomm.McEmcommFixtures
  alias McEmcomm.Operations
  alias McEmcomm.StorageMock

  setup :verify_on_exit!

  # Downtown Rochester, NY — the operation fixture's default location.
  @in_radius %Geo.Point{coordinates: {-77.6090, 43.1568}, srid: 4326}
  # Buffalo, NY — ~90km away, outside any reasonable geofence.
  @far_away %Geo.Point{coordinates: {-78.8784, 42.8864}, srid: 4326}

  describe "match_location/2 — real PostGIS ST_DWithin/ST_Distance" do
    test "matches a point inside the geofence during the operation window" do
      operation = McEmcommFixtures.operation_fixture()
      now = DateTime.utc_now()

      assert {location, matched_operation} = Operations.match_location(@in_radius, now)
      assert matched_operation.id == operation.id
      assert location.name == "Primary Site"
    end

    test "does not match a point outside the geofence radius" do
      McEmcommFixtures.operation_fixture()
      now = DateTime.utc_now()

      assert Operations.match_location(@far_away, now) == nil
    end

    test "does not match before the operation window starts" do
      McEmcommFixtures.operation_fixture(%{
        "starts_at" => DateTime.add(DateTime.utc_now(), 3600, :second),
        "ends_at" => DateTime.add(DateTime.utc_now(), 7200, :second)
      })

      assert Operations.match_location(@in_radius, DateTime.utc_now()) == nil
    end

    test "does not match after the operation window ends (expired)" do
      McEmcommFixtures.operation_fixture(%{
        "starts_at" => DateTime.add(DateTime.utc_now(), -7200, :second),
        "ends_at" => DateTime.add(DateTime.utc_now(), -3600, :second)
      })

      assert Operations.match_location(@in_radius, DateTime.utc_now()) == nil
    end

    test "picks the nearest of two in-range locations, ordered by ST_Distance" do
      creator = AccountsFixtures.user_fixture()
      now = DateTime.utc_now()

      {:ok, operation} =
        Operations.create_operation_with_locations(
          %{
            "title" => "Multi-site",
            "starts_at" => DateTime.add(now, -3600, :second),
            "ends_at" => DateTime.add(now, 3600, :second),
            "visibility" => "members",
            "created_by_id" => creator.id
          },
          [
            %{
              "name" => "Near",
              "point" => %Geo.Point{coordinates: {-77.6090, 43.1568}, srid: 4326},
              "geofence_radius_m" => 2000
            },
            %{
              "name" => "Far",
              "point" => %Geo.Point{coordinates: {-77.6300, 43.1700}, srid: 4326},
              "geofence_radius_m" => 5000
            }
          ]
        )

      assert {location, matched} = Operations.match_location(@in_radius, now)
      assert matched.id == operation.id
      assert location.name == "Near"
    end
  end

  describe "list_operations/1 with :active_at" do
    test "keeps only operations whose window contains the instant" do
      now = DateTime.utc_now()
      current = McEmcommFixtures.operation_fixture(%{"title" => "Current"})

      McEmcommFixtures.operation_fixture(%{
        "title" => "Tomorrow",
        "starts_at" => DateTime.add(now, 86_400, :second),
        "ends_at" => DateTime.add(now, 90_000, :second)
      })

      McEmcommFixtures.operation_fixture(%{
        "title" => "Yesterday",
        "starts_at" => DateTime.add(now, -90_000, :second),
        "ends_at" => DateTime.add(now, -86_400, :second)
      })

      assert Enum.map(Operations.list_operations(active_at: now), & &1.id) == [current.id]
      assert Operations.active_id?(current.id)
      assert Enum.count(Operations.list_operations()) == 3
    end
  end

  describe "get_operation!/1" do
    test "lists attachments in the order they were added, wherever their rows are stored" do
      operation = McEmcommFixtures.operation_fixture()
      other = McEmcommFixtures.operation_fixture()
      first = McEmcommFixtures.operation_attachment_fixture(operation)
      second = McEmcommFixtures.operation_attachment_fixture(operation)

      # Changing the indexed operation_id and back stores the first row after the
      # second, so a query without an order returns it last.
      first
      |> Ecto.Changeset.change(operation_id: other.id)
      |> Repo.update!()
      |> Ecto.Changeset.change(operation_id: operation.id)
      |> Repo.update!()

      attachments = Operations.get_operation!(operation.id).attachments
      assert Enum.map(attachments, & &1.id) == [first.id, second.id]
    end
  end

  describe "copy_operation/3" do
    test "copies locations and attachments to a new operation with its own window" do
      now = DateTime.utc_now()
      copier = AccountsFixtures.user_fixture()

      source =
        McEmcommFixtures.operation_fixture(
          %{"title" => "Field Day", "description" => "Annual", "visibility" => "public"},
          %{"name" => "HQ", "geofence_radius_m" => 250, "notes" => "Gate B"}
        )

      {:ok, _} =
        Operations.create_operation_attachment(%{
          operation_id: source.id,
          key: "operation-attachments/original.pdf",
          filename: "plan.pdf",
          content_type: "application/pdf",
          description: "Operations plan",
          uploaded_by_id: source.created_by_id
        })

      expect(StorageMock, :copy_object, fn "operation-attachments/original.pdf", new_key ->
        assert new_key =~ ~r/^operation-attachments\/[0-9a-f-]{36}\.pdf$/
        :ok
      end)

      course =
        McEmcommFixtures.operation_attachment_fixture(source, %{
          key: "operation-attachments/course.gpx"
        })

      expect(StorageMock, :get_object, fn "operation-attachments/course.gpx" ->
        {:ok, McEmcommFixtures.gpx_fixture("rochester_road_cycling.gpx")}
      end)

      {:ok, %{routes: [source_route]}} = Operations.import_gpx(course)

      expect(StorageMock, :copy_object, fn "operation-attachments/course.gpx", _new_key -> :ok end)

      attrs = %{
        "title" => "Field Day 2027",
        "description" => "Annual",
        "visibility" => "public",
        "starts_at" => DateTime.add(now, 86_400, :second),
        "ends_at" => DateTime.add(now, 90_000, :second),
        "created_by_id" => copier.id
      }

      assert {:ok, copy} = Operations.copy_operation(source, attrs, copier.id)
      copy = Operations.get_operation!(copy.id)

      assert copy.id != source.id
      assert copy.title == "Field Day 2027"
      assert copy.created_by_id == copier.id

      assert [location] = copy.locations
      assert location.name == "HQ"
      assert location.geofence_radius_m == 250
      assert location.notes == "Gate B"
      assert location.point.coordinates == hd(source.locations).point.coordinates

      assert [attachment, copied_course] = Enum.sort_by(copy.attachments, & &1.id)
      assert attachment.filename == "plan.pdf"
      assert attachment.description == "Operations plan"
      assert attachment.uploaded_by_id == copier.id
      assert attachment.key != "operation-attachments/original.pdf"

      # The route is copied as stored and hangs off the copied file.
      assert [route] = copy.routes
      assert route.id != source_route.id
      assert route.attachment_id == copied_course.id

      assert {route.name, route.path, route.length_m} ==
               {source_route.name, source_route.path, source_route.length_m}

      # The source is untouched.
      source = Operations.get_operation!(source.id)

      assert [%{key: "operation-attachments/original.pdf"}, _course] =
               Enum.sort_by(source.attachments, & &1.id)

      assert source.routes == [source_route]
    end

    test "returns the operation changeset when the new window is invalid" do
      source = McEmcommFixtures.operation_fixture()

      assert {:error, %Ecto.Changeset{} = changeset} =
               Operations.copy_operation(
                 source,
                 %{"title" => "No dates", "created_by_id" => source.created_by_id},
                 source.created_by_id
               )

      assert %{starts_at: ["can't be blank"]} = errors_on(changeset)
      assert Enum.count(Operations.list_operations()) == 1
    end
  end

  describe "import_gpx/1" do
    test "stores one simplified route per track or route and returns named waypoints" do
      operation = McEmcommFixtures.operation_fixture()
      attachment = McEmcommFixtures.operation_attachment_fixture(operation)
      key = attachment.key

      expect(StorageMock, :get_object, fn ^key ->
        {:ok, McEmcommFixtures.gpx_fixture("charity_ride.gpx")}
      end)

      assert {:ok, %{routes: routes, waypoints: waypoints}} = Operations.import_gpx(attachment)

      # The unnamed track takes the file's name and its place among several.
      assert Enum.map(routes, &{&1.name, &1.position}) == [
               {"25 Mile Loop", 0},
               {"50 Mile Loop", 1},
               {"course 3", 2}
             ]

      [_loop_25, loop_50, _unnamed] = routes
      assert %Geo.MultiLineString{coordinates: [[_ | _], [_, _]], srid: 4326} = loop_50.path
      # Two separate segments: roughly 27 km and 8 km, with the gap not counted.
      assert_in_delta loop_50.length_m, 33_500, 1_500

      assert Enum.map(waypoints, & &1.name) == ["Start / Finish", "Rest Stop 1", "Waypoint 3"]
      assert Operations.get_operation!(operation.id).routes == routes
      # Nothing becomes a location until the admin chooses it.
      assert [%{name: "Primary Site"}] = Operations.get_operation!(operation.id).locations
    end

    test "simplifies a recorded ride without changing its ends or its length" do
      operation = McEmcommFixtures.operation_fixture()

      attachment =
        McEmcommFixtures.operation_attachment_fixture(operation, %{filename: "Evening Ride.GPX"})

      xml = McEmcommFixtures.gpx_fixture("rochester_road_cycling.gpx")
      {:ok, %{routes: [%{segments: [uploaded]}]}} = McEmcomm.Gpx.parse(xml)
      expect(StorageMock, :get_object, fn _key -> {:ok, xml} end)

      assert {:ok, %{routes: [route], waypoints: []}} = Operations.import_gpx(attachment)
      assert route.name == "Rochester Road Cycling"
      assert %Geo.MultiLineString{coordinates: [stored]} = route.path
      assert length(stored) < length(uploaded)
      assert hd(stored) == hd(uploaded)
      assert List.last(stored) == List.last(uploaded)
      assert route.length_m > 30_000
    end

    test "importing the same attachment again replaces its routes only" do
      operation = McEmcommFixtures.operation_fixture()
      first = McEmcommFixtures.operation_attachment_fixture(operation, %{filename: "a.gpx"})
      second = McEmcommFixtures.operation_attachment_fixture(operation, %{filename: "b.gpx"})

      stub(StorageMock, :get_object, fn _key ->
        {:ok, McEmcommFixtures.gpx_fixture("rochester_road_cycling.gpx")}
      end)

      {:ok, %{routes: [kept]}} = Operations.import_gpx(first)
      {:ok, %{routes: [_]}} = Operations.import_gpx(second)
      {:ok, %{routes: [replacement]}} = Operations.import_gpx(second)

      assert [^kept, ^replacement] = Operations.get_operation!(operation.id).routes
      assert replacement.position == 1
    end

    test "tells repeated and unnamed waypoints apart" do
      operation = McEmcommFixtures.operation_fixture()
      attachment = McEmcommFixtures.operation_attachment_fixture(operation)

      expect(StorageMock, :get_object, fn _key ->
        {:ok,
         """
         <gpx>
           <wpt lat="43.1" lon="-77.6"><name>Rest Stop</name></wpt>
           <wpt lat="43.2" lon="-77.7"><name>Rest Stop</name></wpt>
           <wpt lat="43.3" lon="-77.8"/>
         </gpx>
         """}
      end)

      assert {:ok, %{routes: [], waypoints: waypoints}} = Operations.import_gpx(attachment)
      assert Enum.map(waypoints, & &1.name) == ["Rest Stop", "Rest Stop (2)", "Waypoint 3"]
    end

    test "a repeated waypoint does not take a name the file uses itself" do
      operation = McEmcommFixtures.operation_fixture()
      attachment = McEmcommFixtures.operation_attachment_fixture(operation)

      wpts =
        for name <- ["Stop", "Stop (2)", "Stop", "Stop", "Stop (2)"],
            do: ~s(<wpt lat="43.1" lon="-77.6"><name>#{name}</name></wpt>)

      expect(StorageMock, :get_object, fn _key -> {:ok, "<gpx>#{wpts}</gpx>"} end)

      assert {:ok, waypoints} = Operations.read_waypoints(attachment)

      assert Enum.map(waypoints, & &1.name) ==
               ["Stop", "Stop (2)", "Stop (3)", "Stop (4)", "Stop (2) (2)"]
    end

    test "read_waypoints/1 returns the same waypoints and leaves the routes alone" do
      operation = McEmcommFixtures.operation_fixture()
      attachment = McEmcommFixtures.operation_attachment_fixture(operation)

      expect(StorageMock, :get_object, 2, fn _key ->
        {:ok, McEmcommFixtures.gpx_fixture("charity_ride.gpx")}
      end)

      {:ok, %{waypoints: waypoints}} = Operations.import_gpx(attachment)
      routes = Operations.get_operation!(operation.id).routes

      assert Operations.read_waypoints(attachment) == {:ok, waypoints}
      # The same rows, not equal ones drawn again.
      assert Operations.get_operation!(operation.id).routes == routes

      expect(StorageMock, :get_object, fn _key -> {:error, {:http_status, 404}} end)
      assert Operations.read_waypoints(attachment) == {:error, :unavailable}
    end

    test "an unreadable or non-GPX file leaves existing routes alone" do
      operation = McEmcommFixtures.operation_fixture()
      attachment = McEmcommFixtures.operation_attachment_fixture(operation)

      expect(StorageMock, :get_object, fn _key ->
        {:ok, McEmcommFixtures.gpx_fixture("rochester_road_cycling.gpx")}
      end)

      {:ok, %{routes: [route]}} = Operations.import_gpx(attachment)

      expect(StorageMock, :get_object, fn _key -> {:error, {:http_status, 404}} end)
      assert Operations.import_gpx(attachment) == {:error, :unavailable}

      expect(StorageMock, :get_object, fn _key -> {:ok, "<html>not gpx</html>"} end)
      assert Operations.import_gpx(attachment) == {:error, :invalid_gpx}

      assert Operations.get_operation!(operation.id).routes == [route]
    end

    test "routes go with their attachment" do
      operation = McEmcommFixtures.operation_fixture()
      attachment = McEmcommFixtures.operation_attachment_fixture(operation)

      expect(StorageMock, :get_object, fn _key ->
        {:ok, McEmcommFixtures.gpx_fixture("rochester_road_cycling.gpx")}
      end)

      {:ok, %{routes: [_]}} = Operations.import_gpx(attachment)
      {:ok, _} = Operations.delete_operation_attachment(attachment)

      assert Operations.get_operation!(operation.id).routes == []
    end

    test "gpx_attachment?/1 goes by file name" do
      operation = McEmcommFixtures.operation_fixture()

      assert Operations.gpx_attachment?(McEmcommFixtures.operation_attachment_fixture(operation))

      refute Operations.gpx_attachment?(
               McEmcommFixtures.operation_attachment_fixture(operation, %{filename: "plan.pdf"})
             )
    end
  end

  describe "import_waypoints/3" do
    setup do
      operation = McEmcommFixtures.operation_fixture()

      waypoints = [
        %{
          name: "Rest Stop 1",
          description: "Water and first aid",
          point: %Geo.Point{coordinates: {-77.73, 43.271}, srid: 4326}
        },
        %{
          name: "Primary Site",
          description: nil,
          point: %Geo.Point{coordinates: {-77.6, 43.2}, srid: 4326}
        }
      ]

      %{operation: operation, waypoints: waypoints}
    end

    test "adds locations after the existing ones and skips names already in use",
         %{operation: operation, waypoints: waypoints} do
      assert Operations.import_waypoints(operation, waypoints, 150) ==
               {:ok, %{added: 1, skipped: 1}}

      assert [primary, rest_stop] = Operations.get_operation!(operation.id).locations
      # The existing location is untouched.
      assert primary.geofence_radius_m == 500
      assert primary.point.coordinates == {-77.6088, 43.1566}

      assert rest_stop.name == "Rest Stop 1"
      assert rest_stop.notes == "Water and first aid"
      assert rest_stop.geofence_radius_m == 150
      assert rest_stop.position == 1
      assert rest_stop.point.coordinates == {-77.73, 43.271}

      # A second import of the same file adds nothing.
      assert Operations.import_waypoints(operation, waypoints, 150) ==
               {:ok, %{added: 0, skipped: 2}}
    end

    test "an unusable radius adds nothing", %{operation: operation, waypoints: waypoints} do
      assert {:error, %Ecto.Changeset{} = changeset} =
               Operations.import_waypoints(operation, waypoints, 0)

      assert %{geofence_radius_m: [_]} = errors_on(changeset)
      assert [_primary] = Operations.get_operation!(operation.id).locations
    end
  end

  describe "rsvp/3" do
    test "records a response, replaces it on repeat, and orders the list going-first" do
      operation = McEmcommFixtures.operation_fixture()
      going = McEmcommFixtures.member_fixture(%{name: "Zed Going"})
      maybe = McEmcommFixtures.member_fixture(%{name: "Amy Maybe"})

      assert {:ok, rsvp} = Operations.rsvp(operation, going.id, %{"response" => "no"})
      assert rsvp.response == :no
      assert rsvp.note == nil

      assert {:ok, replaced} =
               Operations.rsvp(operation, going.id, %{"response" => "yes", "note" => "  1400  "})

      assert replaced.id == rsvp.id
      assert replaced.response == :yes
      assert replaced.note == "1400"

      assert {:ok, _} = Operations.rsvp(operation, maybe.id, %{"response" => "maybe"})

      assert [%{member_id: first}, %{member_id: second}] = Operations.list_rsvps(operation.id)
      assert {first, second} == {going.id, maybe.id}

      assert Operations.rsvp_counts(Operations.list_rsvps(operation.id)) == %{
               yes: 1,
               maybe: 1,
               no: 0
             }

      assert Operations.get_rsvp(operation.id, going.id).response == :yes
    end

    test "saves notes up to the limit, past the 255 the column once held" do
      operation = McEmcommFixtures.operation_fixture()
      member = McEmcommFixtures.member_fixture()

      # The last is 500 characters as the changeset counts them, 1000 code points.
      for note <- [
            String.duplicate("x", 256),
            String.duplicate("x", 500),
            String.duplicate("e\u0301", 500)
          ] do
        assert {:ok, _rsvp} =
                 Operations.rsvp(operation, member.id, %{"response" => "yes", "note" => note})

        assert Operations.get_rsvp(operation.id, member.id).note == note
      end
    end

    test "rejects an unknown response and an over-long note" do
      operation = McEmcommFixtures.operation_fixture()
      member = McEmcommFixtures.member_fixture()

      assert {:error, changeset} = Operations.rsvp(operation, member.id, %{"response" => "later"})
      assert %{response: [_]} = errors_on(changeset)

      note = String.duplicate("x", 501)

      assert {:error, changeset} =
               Operations.rsvp(operation, member.id, %{"response" => "yes", "note" => note})

      assert %{note: [_]} = errors_on(changeset)
      assert Operations.get_rsvp(operation.id, member.id) == nil
    end

    test "refuses once the operation has ended" do
      now = DateTime.utc_now()

      ended =
        McEmcommFixtures.operation_fixture(%{
          "starts_at" => DateTime.add(now, -7200, :second),
          "ends_at" => DateTime.add(now, -3600, :second)
        })

      member = McEmcommFixtures.member_fixture()

      assert Operations.ended?(ended)

      assert {:error, :operation_ended} =
               Operations.rsvp(ended, member.id, %{"response" => "yes"})

      assert Operations.list_rsvps(ended.id) == []
    end

    test "RSVPs go with the operation and with the member" do
      operation = McEmcommFixtures.operation_fixture()
      member = McEmcommFixtures.member_fixture()
      {:ok, _} = Operations.rsvp(operation, member.id, %{"response" => "yes"})

      {:ok, _} = Operations.delete_operation(operation)
      assert Operations.get_rsvp(operation.id, member.id) == nil

      other = McEmcommFixtures.operation_fixture()
      {:ok, _} = Operations.rsvp(other, member.id, %{"response" => "maybe"})
      McEmcomm.Repo.delete!(member)
      assert Operations.list_rsvps(other.id) == []
    end
  end

  describe "tactical call signs (§33)" do
    setup do
      %{
        operation: McEmcommFixtures.operation_fixture(),
        member: McEmcommFixtures.member_fixture(%{call_sign: "W2TAC"})
      }
    end

    test "plans, replaces, and removes a member's tactical call sign", %{
      operation: operation,
      member: member
    } do
      assert {:ok, %{tactical_call_sign: "SAG1"}} =
               Operations.set_tactical_call_sign(operation, member.id, " SAG1 ")

      assert Operations.planned_tactical_call_sign(operation.id, member.id) == "SAG1"

      assert {:ok, %{tactical_call_sign: "SAG2"}} =
               Operations.set_tactical_call_sign(operation, member.id, "SAG2")

      assert [%{tactical_call_sign: "SAG2", member: %{id: id}}] =
               Operations.list_tactical_call_signs(operation.id)

      assert id == member.id
      assert Operations.tactical_call_signs_by_member(operation.id) == %{member.id => "SAG2"}

      assert [%{tactical_call_sign: "SAG2"}] =
               Operations.get_operation!(operation.id).tactical_call_signs

      assert {:ok, nil} = Operations.set_tactical_call_sign(operation, member.id, "")
      assert Operations.list_tactical_call_signs(operation.id) == []
      assert is_nil(Operations.planned_tactical_call_sign(operation.id, member.id))
    end

    test "a tactical call sign names one member per operation, whatever its case", %{
      operation: operation,
      member: member
    } do
      other = McEmcommFixtures.member_fixture()
      {:ok, _} = Operations.set_tactical_call_sign(operation, member.id, "SAG1")

      assert {:error, changeset} = Operations.set_tactical_call_sign(operation, other.id, "sag1")

      assert %{tactical_call_sign: ["is already assigned on this operation"]} =
               errors_on(changeset)

      # Another operation is free to use the same one.
      elsewhere = McEmcommFixtures.operation_fixture()
      assert {:ok, _} = Operations.set_tactical_call_sign(elsewhere, other.id, "SAG1")
    end

    test "is bounded in length", %{operation: operation, member: member} do
      assert {:error, changeset} =
               Operations.set_tactical_call_sign(operation, member.id, String.duplicate("A", 33))

      assert %{tactical_call_sign: [_too_long]} = errors_on(changeset)
    end
  end

  describe "record_attendance/4 by an administrator" do
    setup do
      %{member: McEmcommFixtures.member_fixture(), now: DateTime.utc_now()}
    end

    test "records an approved member, also after the operation ended", %{member: member, now: now} do
      ended =
        McEmcommFixtures.operation_fixture(%{
          "starts_at" => DateTime.add(now, -7200, :second),
          "ends_at" => DateTime.add(now, -3600, :second)
        })

      assert {:ok, _} = Operations.record_attendance(ended.id, member.id, :admin)
      assert [%{source: :admin, member_id: id}] = Operations.list_attendance(ended.id)
      assert id == member.id
    end

    test "keeps the record a member already has", %{member: member} do
      operation = McEmcommFixtures.operation_fixture()
      {:ok, first} = Operations.record_attendance(operation.id, member.id, :manual)

      assert {:ok, _} = Operations.record_attendance(operation.id, member.id, :admin)
      assert [kept] = Operations.list_attendance(operation.id)
      assert {kept.id, kept.source} == {first.id, :manual}
    end

    test "is refused for anyone but an approved member" do
      operation = McEmcommFixtures.operation_fixture()
      pending = McEmcommFixtures.pending_member_fixture()

      for id <- [pending.id, 0] do
        assert {:error, :not_approved} = Operations.record_attendance(operation.id, id, :admin)
      end

      assert Operations.list_attendance(operation.id) == []
    end

    test "is refused before the operation starts", %{member: member, now: now} do
      upcoming =
        McEmcommFixtures.operation_fixture(%{
          "starts_at" => DateTime.add(now, 3600, :second),
          "ends_at" => DateTime.add(now, 7200, :second)
        })

      assert {:error, :not_started} =
               Operations.record_attendance(upcoming.id, member.id, :admin)
    end
  end
end
