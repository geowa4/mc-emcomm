defmodule McEmcomm.NetTest do
  use McEmcomm.DataCase, async: true

  alias McEmcomm.Locations
  alias McEmcomm.McEmcommFixtures
  alias McEmcomm.Members
  alias McEmcomm.Net
  alias McEmcomm.Operations

  describe "the roster" do
    test "lists check-ins in the order they were made, wherever their rows are stored" do
      starter = McEmcommFixtures.member_fixture(%{call_sign: "W2NCO"})
      session = McEmcommFixtures.net_session_fixture(starter)
      other = McEmcommFixtures.net_session_fixture(starter)
      {:ok, _} = Net.check_in(session, %{"call_sign" => "W2ABC"})
      {:ok, _} = Net.check_in(session, %{"call_sign" => "W2XYZ"})

      # Changing the indexed net_session_id and back stores the first row after
      # the others, so a query without an order returns it last.
      Net.NetCheckin
      |> Repo.get_by!(net_session_id: session.id, call_sign: "W2NCO")
      |> Ecto.Changeset.change(net_session_id: other.id)
      |> Repo.update!()
      |> Ecto.Changeset.change(net_session_id: session.id)
      |> Repo.update!()

      in_order = ["W2NCO", "W2ABC", "W2XYZ"]
      assert Enum.map(Net.get_session!(session.id).checkins, & &1.call_sign) == in_order
      assert Enum.map(Net.get_session(session.id).checkins, & &1.call_sign) == in_order
    end
  end

  describe "check-in location snapshots" do
    test "a matched member's QTH is snapshotted by default" do
      member = McEmcommFixtures.member_fixture(%{call_sign: "W2QTH"})
      point = McEmcommFixtures.geo_point(-77.7, 43.2)
      {:ok, _} = Members.update_profile(member, %{qth_point: point})

      starter = McEmcommFixtures.member_fixture()
      session = McEmcommFixtures.net_session_fixture(starter)

      {:ok, checkin} = Net.check_in(session, %{"call_sign" => "W2QTH"})
      assert checkin.location_name == "QTH"
      assert checkin.location_point.coordinates == point.coordinates
    end

    test "no location for an unmatched call sign or a member without a QTH point" do
      member = McEmcommFixtures.member_fixture(%{call_sign: "W2NOP"})
      starter = McEmcommFixtures.member_fixture()
      session = McEmcommFixtures.net_session_fixture(starter)

      {:ok, unmatched} = Net.check_in(session, %{"call_sign" => "W2XYZ"})
      assert is_nil(unmatched.location_name)
      assert is_nil(unmatched.location_point)

      {:ok, no_qth} = Net.check_in(session, %{"call_sign" => "W2NOP"})
      assert no_qth.member_id == member.id
      assert is_nil(no_qth.location_point)
    end

    test "a default location reference copies its name and point, surviving later edits" do
      location = McEmcommFixtures.default_location_fixture(%{name: "NW"})
      starter = McEmcommFixtures.member_fixture()
      session = McEmcommFixtures.net_session_fixture(starter)

      {:ok, checkin} =
        Net.check_in(session, %{
          "call_sign" => "W2ABC",
          "location_ref" => "default:#{location.id}"
        })

      assert checkin.location_name == "NW"
      assert checkin.location_point.coordinates == location.point.coordinates

      # The snapshot is a copy: editing the catalog entry leaves history alone.
      {:ok, _} =
        Locations.update_default_location(location, %{
          name: "Renamed",
          point: McEmcommFixtures.geo_point(-70.0, 40.0)
        })

      reloaded = Repo.get!(Net.NetCheckin, checkin.id)
      assert reloaded.location_name == "NW"
      assert reloaded.location_point.coordinates == location.point.coordinates
    end

    test "an unknown location reference yields no location" do
      starter = McEmcommFixtures.member_fixture()
      session = McEmcommFixtures.net_session_fixture(starter)

      {:ok, checkin} =
        Net.check_in(session, %{"call_sign" => "W2ABC", "location_ref" => "default:999999"})

      assert is_nil(checkin.location_name)
      assert is_nil(checkin.location_point)
    end

    test "an operation location is honored only for the session's operation" do
      operation = McEmcommFixtures.operation_fixture()
      [op_location] = operation.locations
      starter = McEmcommFixtures.member_fixture()

      plain = McEmcommFixtures.net_session_fixture(starter)

      {:ok, rejected} =
        Net.check_in(plain, %{"call_sign" => "W2ABC", "location_ref" => "op:#{op_location.id}"})

      assert is_nil(rejected.location_name)

      assigned =
        McEmcommFixtures.net_session_fixture(starter, %{"operation_id" => operation.id})

      {:ok, accepted} =
        Net.check_in(assigned, %{"call_sign" => "W2ABC", "location_ref" => "op:#{op_location.id}"})

      assert accepted.location_name == op_location.name
      assert accepted.location_point.coordinates == op_location.point.coordinates
    end

    test "update_checkin keeps, clears, or re-resolves the snapshot by ref" do
      member = McEmcommFixtures.member_fixture(%{call_sign: "W2QTH"})
      {:ok, _} = Members.update_profile(member, %{qth_point: McEmcommFixtures.geo_point()})
      location = McEmcommFixtures.default_location_fixture(%{name: "SE"})

      starter = McEmcommFixtures.member_fixture()
      session = McEmcommFixtures.net_session_fixture(starter)
      {:ok, checkin} = Net.check_in(session, %{"call_sign" => "W2QTH"})
      assert checkin.location_name == "QTH"

      # A blank ref keeps the current snapshot.
      {:ok, kept} = Net.update_checkin(session, checkin, %{"call_sign" => "W2QTH"})
      assert kept.location_name == "QTH"

      # A location ref replaces it.
      {:ok, relocated} =
        Net.update_checkin(session, checkin, %{
          "call_sign" => "W2QTH",
          "location_ref" => "default:#{location.id}"
        })

      assert relocated.location_name == "SE"

      # "qth" re-snapshots from the member profile; "none" clears it.
      {:ok, requeried} =
        Net.update_checkin(session, relocated, %{"call_sign" => "W2QTH", "location_ref" => "qth"})

      assert requeried.location_name == "QTH"

      {:ok, cleared} =
        Net.update_checkin(session, requeried, %{"call_sign" => "W2QTH", "location_ref" => "none"})

      assert is_nil(cleared.location_name)
      assert is_nil(cleared.location_point)
    end
  end

  describe "net control" do
    test "the starter is the initial net control operator" do
      starter = McEmcommFixtures.member_fixture()
      session = McEmcommFixtures.net_session_fixture(starter)
      assert session.net_control_member_id == starter.id
    end

    test "only approved members may be assigned" do
      starter = McEmcommFixtures.member_fixture()
      pending = McEmcommFixtures.pending_member_fixture()
      session = McEmcommFixtures.net_session_fixture(starter)

      assert {:error, :not_approved} = Net.assign_net_control(session, pending)

      approved = McEmcommFixtures.member_fixture()
      {:ok, session} = Net.assign_net_control(session, approved)
      assert session.net_control_member_id == approved.id
    end

    test "checking out the net control operator vacates the role; others do not" do
      starter = McEmcommFixtures.member_fixture(%{call_sign: "W2NCO"})
      other = McEmcommFixtures.member_fixture(%{call_sign: "W2OTH"})
      session = McEmcommFixtures.net_session_fixture(starter)

      {:ok, other_checkin} = Net.check_in(session, %{"call_sign" => "W2OTH"})
      assert other_checkin.member_id == other.id

      {:ok, _} = Net.check_out(other_checkin)
      assert Net.get_session!(session.id).net_control_member_id == starter.id

      [ncs_checkin] =
        Enum.filter(Net.get_session!(session.id).checkins, &(&1.member_id == starter.id))

      {:ok, _} = Net.check_out(ncs_checkin)
      assert is_nil(Net.get_session!(session.id).net_control_member_id)
    end

    test "ending the net keeps the last net control operator on record" do
      starter = McEmcommFixtures.member_fixture(%{call_sign: "W2NCO"})
      session = McEmcommFixtures.net_session_fixture(starter)

      {:ok, _ended} = Net.end_session(session)
      assert Net.get_session!(session.id).net_control_member_id == starter.id
    end
  end

  describe "operation assignment" do
    test "assign_operation sets and clears the operation" do
      starter = McEmcommFixtures.member_fixture()
      operation = McEmcommFixtures.operation_fixture()
      session = McEmcommFixtures.net_session_fixture(starter)

      {:ok, session} = Net.assign_operation(session, operation.id)
      assert session.operation_id == operation.id
      assert [_location] = session.operation.locations

      {:ok, session} = Net.assign_operation(session, nil)
      assert is_nil(session.operation_id)
    end

    test "only an operation in progress may be assigned or started with" do
      starter = McEmcommFixtures.member_fixture()
      now = DateTime.utc_now()

      tomorrow =
        McEmcommFixtures.operation_fixture(%{
          "starts_at" => DateTime.add(now, 86_400, :second),
          "ends_at" => DateTime.add(now, 90_000, :second)
        })

      session = McEmcommFixtures.net_session_fixture(starter)

      assert {:error, changeset} = Net.assign_operation(session, tomorrow.id)
      assert %{operation_id: ["must be in progress"]} = errors_on(changeset)

      assert {:error, changeset} =
               Net.start_session(starter, %{
                 "name" => "Early",
                 "aprs_keyword" => "EARLY",
                 "operation_id" => tomorrow.id
               })

      assert %{operation_id: ["must be in progress"]} = errors_on(changeset)
    end
  end

  describe "nearest stations (§32)" do
    # Stations placed due north of the target, so the order is unambiguous.
    defp station(session, call_sign, lat) do
      location =
        McEmcommFixtures.default_location_fixture(%{
          name: "Post #{call_sign} #{lat}",
          point: McEmcommFixtures.geo_point(-77.6, lat)
        })

      {:ok, checkin} =
        Net.check_in(session, %{
          "call_sign" => call_sign,
          "location_ref" => "default:#{location.id}"
        })

      checkin
    end

    setup do
      session = McEmcommFixtures.net_session_fixture(McEmcommFixtures.member_fixture())
      %{session: session, target: McEmcommFixtures.geo_point(-77.6, 43.0)}
    end

    test "ranks stations on the air nearest first with distances in meters", %{
      session: session,
      target: target
    } do
      station(session, "W2FAR", 43.3)
      station(session, "W2NEAR", 43.01)
      station(session, "W2MID", 43.1)

      assert %{stations: stations, unlocated_count: 0} = Net.nearest_stations(session, target)
      assert Enum.map(stations, & &1.checkin.call_sign) == ~w(W2NEAR W2MID W2FAR)

      # 0.01 degrees of latitude is about 1.1 km.
      assert_in_delta hd(stations).distance_m, 1111, 15
    end

    test "preloads the matched member and keeps guests", %{session: session, target: target} do
      member = McEmcommFixtures.member_fixture(%{call_sign: "W2MEM", name: "Pat Member"})
      {:ok, _} = Members.update_profile(member, %{qth_point: McEmcommFixtures.geo_point()})
      {:ok, _} = Net.check_in(session, %{"call_sign" => "W2MEM"})
      station(session, "W2GUEST", 43.01)

      assert %{stations: [guest, matched]} = Net.nearest_stations(session, target)
      assert guest.checkin.member == nil
      assert matched.checkin.member.name == "Pat Member"
    end

    test "honors the limit and breaks ties by call sign", %{session: session, target: target} do
      station(session, "W2BBB", 43.1)
      station(session, "W2AAA", 43.1)
      station(session, "W2CCC", 43.2)

      assert %{stations: stations} = Net.nearest_stations(session, target, 2)
      assert Enum.map(stations, & &1.checkin.call_sign) == ~w(W2AAA W2BBB)
    end

    test "leaves out stations that left and counts those without a position", %{
      session: session,
      target: target
    } do
      gone = station(session, "W2GONE", 43.01)
      {:ok, _} = Net.check_out(gone)
      station(session, "W2HERE", 43.1)
      {:ok, _} = Net.check_in(session, %{"call_sign" => "W2LOST"})

      assert %{stations: [%{checkin: %{call_sign: "W2HERE"}}], unlocated_count: 1} =
               Net.nearest_stations(session, target)
    end

    test "a call sign checked in twice counts once, at its latest position", %{
      session: session,
      target: target
    } do
      station(session, "W2DUP", 43.3)
      latest = station(session, "W2DUP", 43.01)

      assert %{stations: [%{checkin: checkin}]} = Net.nearest_stations(session, target)
      assert checkin.id == latest.id
    end

    test "an ended net has no nearest stations", %{session: session, target: target} do
      station(session, "W2HERE", 43.1)
      {:ok, _} = Net.end_session(session)

      assert %{stations: [], unlocated_count: 0} = Net.nearest_stations(session, target)
    end

    test "ranks across every net given", %{session: session, target: target} do
      other = McEmcommFixtures.net_session_fixture(McEmcommFixtures.member_fixture())
      station(session, "W2ONE", 43.2)
      station(other, "W2TWO", 43.1)

      assert %{stations: stations} = Net.nearest_stations([session, other], target)
      assert Enum.map(stations, & &1.checkin.call_sign) == ~w(W2TWO W2ONE)
      assert %{stations: [], unlocated_count: 0} = Net.nearest_stations([], target)
    end

    test "nearest_target/2 resolves catalog and the net's own operation locations", %{
      session: session
    } do
      catalog = McEmcommFixtures.default_location_fixture(%{name: "EOC"})
      operation = McEmcommFixtures.operation_fixture()
      [op_location] = operation.locations

      assert {:ok, %{name: "EOC", point: %Geo.Point{}}} =
               Net.nearest_target(session, "default:#{catalog.id}")

      # Not this net's operation yet.
      assert :error = Net.nearest_target(session, "op:#{op_location.id}")

      {:ok, session} = Net.assign_operation(session, operation.id)
      assert {:ok, %{name: name}} = Net.nearest_target(session, "op:#{op_location.id}")
      assert name == op_location.name

      for ref <- ["", "qth", "point", "default:0", "op:nope", nil] do
        assert :error = Net.nearest_target(session, ref)
      end
    end

    test "list_active_sessions_for_operation/1 lists only nets on the air for it", %{
      session: session
    } do
      operation = McEmcommFixtures.operation_fixture()
      assert Net.list_active_sessions_for_operation(operation.id) == []

      {:ok, session} = Net.assign_operation(session, operation.id)
      assert [%{id: id}] = Net.list_active_sessions_for_operation(operation.id)
      assert id == session.id

      {:ok, _} = Net.end_session(session)
      assert Net.list_active_sessions_for_operation(operation.id) == []
    end
  end

  describe "tactical call signs (§33)" do
    setup do
      starter = McEmcommFixtures.member_fixture(%{call_sign: "W2NCS"})
      %{starter: starter, session: McEmcommFixtures.net_session_fixture(starter)}
    end

    test "a check-in takes the name it is given, kept as typed", %{session: session} do
      {:ok, checkin} =
        Net.check_in(session, %{"call_sign" => "w2sag", "tactical_call_sign" => "  Sag   1 "})

      assert checkin.tactical_call_sign == "Sag 1"
      assert Net.NetCheckin.display_name(checkin) == "Sag 1"

      {:ok, plain} = Net.check_in(session, %{"call_sign" => "W2PLN", "tactical_call_sign" => " "})
      assert is_nil(plain.tactical_call_sign)
      assert Net.NetCheckin.display_name(plain) == "W2PLN"
    end

    test "a name in use by another station on the air is refused, whatever its case", %{
      session: session
    } do
      {:ok, _} = Net.check_in(session, %{"call_sign" => "W2ONE", "tactical_call_sign" => "SAG1"})

      assert {:error, changeset} =
               Net.check_in(session, %{"call_sign" => "W2TWO", "tactical_call_sign" => "sag1"})

      assert %{tactical_call_sign: ["is already in use on this net by W2ONE"]} =
               errors_on(changeset)

      # The same station may hold it on a second open check-in.
      assert {:ok, _} =
               Net.check_in(session, %{"call_sign" => "W2ONE", "tactical_call_sign" => "SAG1"})
    end

    test "a name is free again once its station leaves", %{session: session} do
      {:ok, one} =
        Net.check_in(session, %{"call_sign" => "W2ONE", "tactical_call_sign" => "SAG1"})

      {:ok, _} = Net.check_out(one)

      assert {:ok, %{tactical_call_sign: "SAG1"}} =
               Net.check_in(session, %{"call_sign" => "W2TWO", "tactical_call_sign" => "SAG1"})
    end

    test "a returning station keeps its name unless another station took it", %{session: session} do
      {:ok, one} =
        Net.check_in(session, %{"call_sign" => "W2ONE", "tactical_call_sign" => "SAG1"})

      {:ok, _} = Net.check_out(one)

      {:ok, back} = Net.check_in(session, %{"call_sign" => "W2ONE"})
      assert back.tactical_call_sign == "SAG1"
      {:ok, _} = Net.check_out(back)

      {:ok, _} = Net.check_in(session, %{"call_sign" => "W2TWO", "tactical_call_sign" => "SAG1"})
      {:ok, again} = Net.check_in(session, %{"call_sign" => "W2ONE"})
      assert is_nil(again.tactical_call_sign)
    end

    test "a member takes the name planned on the net's operation", %{starter: starter} do
      operation = McEmcommFixtures.operation_fixture()
      planned = McEmcommFixtures.member_fixture(%{call_sign: "W2PLN"})
      {:ok, _} = Operations.set_tactical_call_sign(operation, planned.id, "Rest Stop 2")
      {:ok, _} = Operations.set_tactical_call_sign(operation, starter.id, "Net Control")

      session = McEmcommFixtures.net_session_fixture(starter, %{"operation_id" => operation.id})

      # The operator who starts the net is checked in under their planned name.
      assert [%{call_sign: "W2NCS", tactical_call_sign: "Net Control"}] =
               Net.get_session!(session.id).checkins

      {:ok, checkin} = Net.check_in(session, %{"call_sign" => "W2PLN"})
      assert checkin.tactical_call_sign == "Rest Stop 2"

      # What net control says on the air wins over the plan.
      {:ok, _} = Net.check_out(checkin)

      {:ok, renamed} =
        Net.check_in(session, %{"call_sign" => "W2PLN", "tactical_call_sign" => "Rest Stop 3"})

      assert renamed.tactical_call_sign == "Rest Stop 3"

      # A net on no operation has no plan to draw on.
      other = McEmcommFixtures.net_session_fixture(starter)
      {:ok, unplanned} = Net.check_in(other, %{"call_sign" => "W2PLN"})
      assert is_nil(unplanned.tactical_call_sign)
    end

    test "assigning the operation names the planned stations already on the air", %{
      session: session
    } do
      operation = McEmcommFixtures.operation_fixture()
      planned = McEmcommFixtures.member_fixture(%{call_sign: "W2PLN"})
      named = McEmcommFixtures.member_fixture(%{call_sign: "W2NMD"})
      {:ok, _} = Operations.set_tactical_call_sign(operation, planned.id, "SAG1")
      {:ok, _} = Operations.set_tactical_call_sign(operation, named.id, "SAG2")

      {:ok, _} = Net.check_in(session, %{"call_sign" => "W2PLN"})
      {:ok, _} = Net.check_in(session, %{"call_sign" => "W2NMD", "tactical_call_sign" => "Lead"})
      Net.subscribe(session.id)

      {:ok, session} = Net.assign_operation(session, operation.id)
      assert_receive {:session_updated, _session}

      names = Map.new(session.checkins, &{&1.call_sign, &1.tactical_call_sign})
      assert names == %{"W2NCS" => nil, "W2PLN" => "SAG1", "W2NMD" => "Lead"}
    end

    test "an APRS check-in takes the planned name too", %{starter: starter} do
      operation = McEmcommFixtures.operation_fixture()
      planned = McEmcommFixtures.member_fixture(%{call_sign: "W2APR"})
      {:ok, _} = Operations.set_tactical_call_sign(operation, planned.id, "SAG1")
      session = McEmcommFixtures.net_session_fixture(starter, %{"operation_id" => operation.id})

      {:ok, [checkin]} =
        Net.record_aprs_position(
          McEmcommFixtures.aprs_position_fixture(%{
            station: "W2APR-9",
            call_sign: "W2APR",
            comment: session.aprs_keyword
          })
        )

      assert checkin.tactical_call_sign == "SAG1"
    end

    test "editing a check-in renames or clears it and announces the change", %{session: session} do
      {:ok, one} =
        Net.check_in(session, %{"call_sign" => "W2ONE", "tactical_call_sign" => "SAG1"})

      {:ok, two} = Net.check_in(session, %{"call_sign" => "W2TWO"})
      Net.subscribe(session.id)

      assert {:error, changeset} =
               Net.update_checkin(session, two, %{"tactical_call_sign" => "SAG1"})

      assert %{tactical_call_sign: [_taken]} = errors_on(changeset)

      assert {:ok, %{tactical_call_sign: "SAG2"}} =
               Net.update_checkin(session, two, %{"tactical_call_sign" => "SAG2"})

      assert_receive {:checkin_updated, %{tactical_call_sign: "SAG2"}}

      # Notes alone leave the name as it is; a blank name clears it.
      {:ok, noted} = Net.update_checkin(session, one, %{"notes" => "at the turn"})
      assert noted.tactical_call_sign == "SAG1"
      {:ok, cleared} = Net.update_checkin(session, noted, %{"tactical_call_sign" => ""})
      assert is_nil(cleared.tactical_call_sign)
    end

    test "a call sign correction cannot put one name on two stations", %{session: session} do
      {:ok, first} =
        Net.check_in(session, %{"call_sign" => "W2ONE", "tactical_call_sign" => "SAG1"})

      {:ok, second} = Net.check_in(session, %{"call_sign" => "W2ONE"})
      assert second.tactical_call_sign == "SAG1"
      Net.subscribe(session.id)

      assert {:error, changeset} = Net.update_checkin(session, second, %{"call_sign" => "W2TWO"})

      assert %{tactical_call_sign: ["is already in use on this net by W2ONE"]} =
               errors_on(changeset)

      assert changeset.action == :update
      refute_receive {:checkin_updated, _}
      assert %{call_sign: "W2ONE"} = Repo.get!(Net.NetCheckin, second.id)

      # Changing the name in the same correction, or clearing it, is fine.
      assert {:ok, %{call_sign: "W2TWO", tactical_call_sign: "SAG2"}} =
               Net.update_checkin(session, second, %{
                 "call_sign" => "W2TWO",
                 "tactical_call_sign" => "SAG2"
               })

      assert {:ok, %{call_sign: "W2SIX", tactical_call_sign: nil}} =
               Net.update_checkin(session, first, %{
                 "call_sign" => "W2SIX",
                 "tactical_call_sign" => ""
               })
    end

    test "the only holder of a name may have its call sign corrected", %{session: session} do
      {:ok, only} =
        Net.check_in(session, %{"call_sign" => "W2ONR", "tactical_call_sign" => "SAG1"})

      assert {:ok, %{call_sign: "W2ONE", tactical_call_sign: "SAG1"} = fixed} =
               Net.update_checkin(session, only, %{"call_sign" => "w2one"})

      # Recasing the name while correcting the call sign does not collide with itself.
      assert {:ok, %{call_sign: "W2UNO", tactical_call_sign: "Sag1"}} =
               Net.update_checkin(session, fixed, %{
                 "call_sign" => "W2UNO",
                 "tactical_call_sign" => "Sag1"
               })
    end

    test "a correction is judged on the stored row, not the caller's copy", %{session: session} do
      {:ok, unnamed} = Net.check_in(session, %{"call_sign" => "W2ONE"})
      {:ok, _} = Net.check_in(session, %{"call_sign" => "W2ONE"})
      {:ok, _} = Net.set_tactical_call_sign(session, "W2ONE", "SAG1")
      {:ok, other} = Net.check_in(session, %{"call_sign" => "W2ONE"})

      # `unnamed` predates any naming; `other` carries the name over.
      {:ok, _} = Net.update_checkin(session, unnamed, %{"tactical_call_sign" => "SAG1"})

      assert {:error, _} = Net.update_checkin(session, unnamed, %{"call_sign" => "W2TWO"})
      assert {:error, _} = Net.update_checkin(session, other, %{"call_sign" => "W2TWO"})
    end

    test "a check-in that has left the net may be corrected freely", %{session: session} do
      {:ok, left} =
        Net.check_in(session, %{"call_sign" => "W2ONE", "tactical_call_sign" => "SAG1"})

      {:ok, left} = Net.check_out(left)
      {:ok, _} = Net.check_in(session, %{"call_sign" => "W2ONE"})

      assert {:ok, %{call_sign: "W2TWO", tactical_call_sign: "SAG1"}} =
               Net.update_checkin(session, left, %{"call_sign" => "W2TWO"})
    end

    test "set_tactical_call_sign/3 names the station on the air by call sign", %{session: session} do
      {:ok, _} = Net.check_in(session, %{"call_sign" => "W2ONE"})

      assert {:ok, %{call_sign: "W2ONE", tactical_call_sign: "SAG1"}} =
               Net.set_tactical_call_sign(session, "w2one", "SAG1")

      assert {:ok, %{tactical_call_sign: nil}} = Net.set_tactical_call_sign(session, "W2ONE", nil)
      assert {:error, :not_on_net} = Net.set_tactical_call_sign(session, "W2GONE", "SAG1")
    end

    test "nearest stations carry their names", %{session: session} do
      location = McEmcommFixtures.default_location_fixture()

      {:ok, _} =
        Net.check_in(session, %{
          "call_sign" => "W2ONE",
          "tactical_call_sign" => "SAG1",
          "location_ref" => "default:#{location.id}"
        })

      assert %{stations: [%{checkin: %{tactical_call_sign: "SAG1"}}]} =
               Net.nearest_stations(session, location.point)
    end
  end
end
