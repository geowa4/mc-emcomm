defmodule McEmcomm.MCP.ToolsTest do
  @moduledoc """
  Drives the tools through `McEmcomm.MCP.Tools.Registry.call/3` exactly as
  the transport does, with contexts built from real users, so scope, live
  role, argument validation, and output-schema conformance are all exercised.
  """
  use McEmcomm.DataCase, async: true

  alias McEmcomm.Accounts.Scope
  alias McEmcomm.McEmcommFixtures
  alias McEmcomm.MCP.Context
  alias McEmcomm.MCP.Tools.Registry
  alias McEmcomm.Members
  alias McEmcomm.Net
  alias McEmcomm.OAuth.Scopes
  alias McEmcomm.Operations
  alias McEmcomm.StorageMock

  defp context(user, scopes \\ nil) do
    scope = Scope.for_user(user)

    %Context{
      scope: scope,
      scopes: scopes || Scopes.permitted_for(scope),
      client_id: "test-client",
      token_id: System.unique_integer([:positive])
    }
  end

  defp call!(context, name, args \\ %{}) do
    {:ok, %{"isError" => false, "structuredContent" => structured}} =
      Registry.call(name, args, context)

    structured
  end

  defp error!(context, name, args \\ %{}) do
    {:ok, %{"isError" => true, "content" => [%{"text" => text}]}} =
      Registry.call(name, args, context)

    text
  end

  setup do
    member = McEmcommFixtures.member_fixture(%{call_sign: "W2NET"})
    admin = McEmcommFixtures.admin_scope_fixture().user
    %{member: member, member_ctx: context(member.user), admin: admin, admin_ctx: context(admin)}
  end

  describe "operation routes and attachment downloads (§31)" do
    import Mox

    setup :verify_on_exit!

    setup do
      operation = McEmcommFixtures.operation_fixture()
      attachment = McEmcommFixtures.operation_attachment_fixture(operation)

      expect(StorageMock, :get_object, fn _key ->
        {:ok, McEmcommFixtures.gpx_fixture("charity_ride.gpx")}
      end)

      {:ok, %{routes: routes}} = Operations.import_gpx(attachment)
      %{operation: operation, attachment: attachment, routes: routes}
    end

    test "list_op_routes names each route, its length, and its file", %{
      member_ctx: ctx,
      operation: operation,
      attachment: attachment,
      routes: [first | _]
    } do
      assert %{"routes" => [route, _, _], "next_cursor" => nil} =
               call!(ctx, "list_op_routes", %{"operation_id" => operation.id})

      assert route == %{
               "id" => first.id,
               "name" => "25 Mile Loop",
               "length_m" => first.length_m,
               "position" => 0,
               "attachment" => %{
                 "id" => attachment.id,
                 "filename" => "course.gpx",
                 "content_type" => "application/gpx+xml",
                 "description" => "Course"
               }
             }

      assert error!(ctx, "list_op_routes", %{"operation_id" => 0}) =~ "Invalid arguments"
      assert error!(ctx, "list_op_routes", %{"operation_id" => 999_999}) =~ "not found"
    end

    test "get_op_attachment_url signs a link for an attachment of that operation only", %{
      member_ctx: ctx,
      operation: operation,
      attachment: attachment
    } do
      key = attachment.key

      expect(StorageMock, :presign_download_url, fn ^key ->
        "https://bucket.example.com/signed"
      end)

      assert call!(ctx, "get_op_attachment_url", %{
               "operation_id" => operation.id,
               "attachment_id" => attachment.id
             }) == %{
               "attachment" => %{
                 "id" => attachment.id,
                 "filename" => "course.gpx",
                 "content_type" => "application/gpx+xml",
                 "description" => "Course"
               },
               "url" => "https://bucket.example.com/signed",
               "expires_in_seconds" => 300
             }

      # An attachment id from another operation is not signed.
      other = McEmcommFixtures.operation_fixture()

      assert error!(ctx, "get_op_attachment_url", %{
               "operation_id" => other.id,
               "attachment_id" => attachment.id
             }) =~ "no attachment"
    end

    test "neither tool serves an account without an approved membership", %{
      operation: operation,
      attachment: attachment
    } do
      ctx = context(McEmcomm.AccountsFixtures.user_fixture(), Scopes.all())

      for {tool, args} <- [
            {"list_op_routes", %{"operation_id" => operation.id}},
            {"get_op_attachment_url",
             %{"operation_id" => operation.id, "attachment_id" => attachment.id}}
          ] do
        assert error!(ctx, tool, args) =~ "approved member"
      end
    end
  end

  describe "net logger" do
    test "start_net → add_checkin → list_net_checkins → end_net", %{
      member_ctx: ctx,
      member: member
    } do
      keyword = McEmcommFixtures.unique_aprs_keyword()
      net = call!(ctx, "start_net", %{"name" => "Tuesday Net", "aprs_keyword" => keyword})
      assert net["on_air"]
      assert net["aprs_keyword"] == keyword
      assert net["net_control_member_id"] == member.id

      assert [%{"id" => id}] =
               call!(ctx, "list_active_nets")["nets"] |> Enum.filter(&(&1["id"] == net["id"]))

      assert id == net["id"]

      other = McEmcommFixtures.member_fixture(%{call_sign: "W2ABC"})

      {:ok, _} =
        Members.update_profile(other, %{qth_point: McEmcommFixtures.geo_point(-77.7, 43.2)})

      checkin =
        call!(ctx, "add_checkin", %{
          "net_id" => net["id"],
          "call_sign" => "w2abc",
          "notes" => "mobile"
        })

      assert checkin["call_sign"] == "W2ABC"
      assert checkin["member_id"] == other.id
      assert checkin["member_name"] == other.name
      assert checkin["location_name"] == "QTH"
      assert checkin["location"] == %{"lat" => 43.2, "lng" => -77.7}
      assert is_nil(checkin["ended_at"])

      listing = call!(ctx, "list_net_checkins", %{"net_id" => net["id"]})
      assert listing["net"]["id"] == net["id"]
      assert Enum.map(listing["checkins"], & &1["call_sign"]) == ["W2NET", "W2ABC"]
      assert is_nil(listing["next_cursor"])

      ended = call!(ctx, "end_net", %{"net_id" => net["id"]})
      refute ended["on_air"]
      assert ended["ended_at"]

      assert Enum.all?(
               call!(ctx, "list_net_checkins", %{"net_id" => net["id"]})["checkins"],
               & &1["ended_at"]
             )

      assert error!(ctx, "add_checkin", %{"net_id" => net["id"], "call_sign" => "W2XYZ"}) =~
               "ended"

      # Ending twice is idempotent.
      assert call!(ctx, "end_net", %{"net_id" => net["id"]})["id"] == net["id"]
    end

    test "add_checkin resolves catalog and operation location names, and rejects unknown ones", %{
      member_ctx: ctx
    } do
      location = McEmcommFixtures.default_location_fixture(%{name: "NW Rally"})
      operation = McEmcommFixtures.operation_fixture(%{}, %{"name" => "Staging"})

      net =
        call!(ctx, "start_net", %{
          "aprs_keyword" => McEmcommFixtures.unique_aprs_keyword(),
          "operation_id" => operation.id
        })

      by_catalog =
        call!(ctx, "add_checkin", %{
          "net_id" => net["id"],
          "call_sign" => "W2AAA",
          "location" => "nw rally"
        })

      assert by_catalog["location_name"] == "NW Rally"

      assert by_catalog["location"]["lat"] ==
               McEmcomm.MCP.Tools.Present.point(location.point)["lat"]

      by_op =
        call!(ctx, "add_checkin", %{
          "net_id" => net["id"],
          "call_sign" => "W2BBB",
          "location" => "Staging"
        })

      assert by_op["location_name"] == "Staging"

      none =
        call!(ctx, "add_checkin", %{
          "net_id" => net["id"],
          "call_sign" => "W2CCC",
          "location" => "none"
        })

      assert is_nil(none["location_name"])

      text =
        error!(ctx, "add_checkin", %{
          "net_id" => net["id"],
          "call_sign" => "W2DDD",
          "location" => "Mars"
        })

      assert text =~ "Unknown location"
      assert text =~ "NW Rally"
      assert text =~ "Staging"
    end

    test "add_checkin is idempotent on idempotency_key", %{member_ctx: ctx} do
      net = call!(ctx, "start_net", %{"aprs_keyword" => McEmcommFixtures.unique_aprs_keyword()})
      args = %{"net_id" => net["id"], "call_sign" => "W2IDEM", "idempotency_key" => "retry-1"}

      first = call!(ctx, "add_checkin", args)
      second = call!(ctx, "add_checkin", args)
      assert second["id"] == first["id"]

      third = call!(ctx, "add_checkin", %{args | "idempotency_key" => "retry-2"})
      refute third["id"] == first["id"]

      checkins = call!(ctx, "list_net_checkins", %{"net_id" => net["id"]})["checkins"]
      assert Enum.count(checkins, &(&1["call_sign"] == "W2IDEM")) == 2
    end

    test "unknown nets are reported, not crashed", %{member_ctx: ctx} do
      assert error!(ctx, "end_net", %{"net_id" => 999_999}) =~ "not found"
      assert error!(ctx, "list_net_checkins", %{"net_id" => 999_999}) =~ "not found"
    end

    test "nearest_stations ranks the stations on the air from a place (§32)", %{
      member_ctx: ctx
    } do
      near = McEmcommFixtures.default_location_fixture(%{name: "Near Post"})

      far =
        McEmcommFixtures.default_location_fixture(%{
          name: "Far Post",
          point: McEmcommFixtures.geo_point(-77.6088, 43.3)
        })

      # W2NET starts the net and is checked in without a position.
      net = call!(ctx, "start_net", %{"aprs_keyword" => "NEARX"})
      session = Net.get_session!(net["id"])

      for {call_sign, location} <- [{"W2FAR", far}, {"W2NEAR", near}] do
        {:ok, _} =
          Net.check_in(session, %{
            "call_sign" => call_sign,
            "location_ref" => "default:#{location.id}"
          })
      end

      result =
        call!(ctx, "nearest_stations", %{
          "net_id" => net["id"],
          "default_location_id" => near.id
        })

      assert %{"ranked_by" => "stations_on_air", "members" => []} = result
      assert result["net"]["id"] == net["id"]
      assert ids(result["nets"]) == [net["id"]]
      assert result["target"]["name"] == "Near Post"
      assert result["unlocated_count"] == 1

      assert [%{"call_sign" => "W2NEAR"} = first, %{"call_sign" => "W2FAR"} = second] =
               result["stations"]

      assert first["distance_m"] == 0.0
      assert first["distance_mi"] == 0.0
      assert_in_delta second["distance_mi"], 9.9, 0.2

      by_point =
        call!(ctx, "nearest_stations", %{
          "net_id" => net["id"],
          "point" => %{"lat" => 43.3, "lng" => -77.6088},
          "limit" => 1
        })

      assert by_point["target"]["name"] == nil
      assert [%{"call_sign" => "W2FAR"}] = by_point["stations"]
    end

    test "nearest_stations refuses an ambiguous, foreign, or ended target", %{member_ctx: ctx} do
      net = call!(ctx, "start_net", %{"aprs_keyword" => "NEARY"})
      location = McEmcommFixtures.default_location_fixture()
      [foreign] = McEmcommFixtures.operation_fixture().locations
      args = %{"net_id" => net["id"]}

      assert error!(ctx, "nearest_stations", args) =~ "exactly one"

      assert error!(
               ctx,
               "nearest_stations",
               Map.merge(args, %{
                 "default_location_id" => location.id,
                 "location_id" => foreign.id
               })
             ) =~ "exactly one"

      # A location of an operation the net is not assigned to is not a target.
      assert error!(ctx, "nearest_stations", Map.put(args, "location_id", foreign.id)) =~
               "not found"

      assert error!(ctx, "nearest_stations", Map.put(args, "default_location_id", 999_999)) =~
               "not found"

      assert error!(
               ctx,
               "nearest_stations",
               Map.put(args, "net_id", 999_999) |> Map.put("default_location_id", location.id)
             ) =~ "not found"

      call!(ctx, "end_net", %{"net_id" => net["id"]})

      assert error!(ctx, "nearest_stations", Map.put(args, "default_location_id", location.id)) =~
               "has ended"
    end

    test "nearest_stations falls back to home locations for an operation with no net (§32)", %{
      member: caller,
      member_ctx: ctx
    } do
      operation = McEmcommFixtures.operation_fixture()
      [location | _] = operation.locations
      args = %{"operation_id" => operation.id, "location_id" => location.id}

      far = member_at(McEmcommFixtures.member_fixture(%{name: "Far"}), 43.4)
      near = member_at(McEmcommFixtures.member_fixture(%{name: "Near"}), 43.16)
      _pending = member_at(McEmcommFixtures.pending_member_fixture(), 43.16)
      {:ok, _} = Operations.set_tactical_call_sign(operation, near.id, "SAG1")

      # A net on the air that is not this operation's does not count.
      other = call!(ctx, "start_net", %{"aprs_keyword" => "OTHERX"})

      result = call!(ctx, "nearest_stations", args)

      assert %{"ranked_by" => "home_locations", "net" => nil, "nets" => [], "stations" => []} =
               result

      assert result["target"]["name"] == location.name
      # The caller has set no home location.
      assert is_nil(caller.qth_point)
      assert result["unlocated_count"] == 1

      assert [first, second] = result["members"]
      assert %{"id" => id, "name" => "Near", "tactical_call_sign" => "SAG1"} = first
      assert id == near.id
      assert second["id"] == far.id
      assert second["tactical_call_sign"] == nil
      assert first["distance_m"] < second["distance_m"]

      assert Enum.sort(Map.keys(first)) ==
               ~w(call_sign distance_m distance_mi id name tactical_call_sign)

      assert [%{"name" => "Near"}] =
               call!(ctx, "nearest_stations", Map.put(args, "limit", 1))["members"]

      assert Net.get_session!(other["id"]).ended_at == nil
    end

    test "nearest_stations ranks every net on the air for an operation, never homes (§32)", %{
      member_ctx: ctx
    } do
      operation = McEmcommFixtures.operation_fixture()
      [location | _] = operation.locations
      args = %{"operation_id" => operation.id, "location_id" => location.id}
      member_at(McEmcommFixtures.member_fixture(%{name: "At Home"}), 43.16)

      nets =
        for {keyword, call_sign} <- [{"MULTIA", "W2AAA"}, {"MULTIB", "W2BBB"}] do
          net =
            call!(ctx, "start_net", %{
              "aprs_keyword" => keyword,
              "operation_id" => operation.id
            })

          {:ok, _} =
            Net.check_in(Net.get_session!(net["id"]), %{
              "call_sign" => call_sign,
              "location_ref" => "op:#{location.id}"
            })

          net
        end

      result = call!(ctx, "nearest_stations", args)

      assert %{"ranked_by" => "stations_on_air", "net" => nil, "members" => []} = result
      assert ids(result["nets"]) == ids(nets)
      assert Enum.map(result["stations"], & &1["call_sign"]) == ["W2AAA", "W2BBB"]

      for net <- nets, do: call!(ctx, "end_net", %{"net_id" => net["id"]})

      assert %{"ranked_by" => "home_locations", "members" => [%{"name" => "At Home"}]} =
               call!(ctx, "nearest_stations", args)
    end

    test "nearest_stations for an operation takes only that operation's locations (§32)", %{
      member_ctx: ctx
    } do
      operation = McEmcommFixtures.operation_fixture()
      [location | _] = operation.locations
      [foreign | _] = McEmcommFixtures.operation_fixture().locations
      catalog = McEmcommFixtures.default_location_fixture()
      net = call!(ctx, "start_net", %{"aprs_keyword" => "BOTHX"})
      args = %{"operation_id" => operation.id}
      placed = Map.put(args, "location_id", location.id)

      assert error!(ctx, "nearest_stations", %{"location_id" => location.id}) =~
               "exactly one of net_id or operation_id"

      assert error!(ctx, "nearest_stations", Map.put(placed, "net_id", net["id"])) =~
               "exactly one of net_id or operation_id"

      assert error!(ctx, "nearest_stations", Map.put(args, "location_id", foreign.id)) =~
               "not found"

      assert error!(ctx, "nearest_stations", %{placed | "operation_id" => 999_999}) =~ "not found"

      for refused <- [
            args,
            Map.put(args, "default_location_id", catalog.id),
            Map.put(args, "point", %{"lat" => 43.3, "lng" => -77.6}),
            Map.put(placed, "default_location_id", catalog.id)
          ] do
        assert error!(ctx, "nearest_stations", refused) =~ "name the place with location_id"
      end
    end

    defp ids(records), do: records |> Enum.map(& &1["id"]) |> Enum.sort()

    defp member_at(member, lat) do
      {:ok, member} =
        Members.update_profile(member, %{qth_point: McEmcommFixtures.geo_point(-77.6088, lat)})

      member
    end

    test "an admin without a member profile can read nets but not run them", %{admin_ctx: ctx} do
      assert call!(ctx, "list_active_nets")["nets"] |> is_list()
      assert error!(ctx, "start_net", %{"aprs_keyword" => "ADMINX"}) =~ "approved member profile"
    end
  end

  describe "tactical call signs (§33)" do
    test "a station is named at check-in, renamed, and ranked under its name", %{
      member_ctx: ctx
    } do
      location = McEmcommFixtures.default_location_fixture(%{name: "Checkpoint Alpha"})

      net =
        call!(ctx, "start_net", %{"aprs_keyword" => McEmcommFixtures.unique_aprs_keyword()})

      checkin =
        call!(ctx, "add_checkin", %{
          "net_id" => net["id"],
          "call_sign" => "W2SAG",
          "tactical_call_sign" => "SAG1",
          "location" => "Checkpoint Alpha"
        })

      assert checkin["tactical_call_sign"] == "SAG1"

      nearest =
        call!(ctx, "nearest_stations", %{
          "net_id" => net["id"],
          "default_location_id" => location.id
        })

      assert [%{"call_sign" => "W2SAG", "tactical_call_sign" => "SAG1"}] = nearest["stations"]

      # A second station cannot take a name that is on the air.
      assert error!(ctx, "add_checkin", %{
               "net_id" => net["id"],
               "call_sign" => "W2TWO",
               "tactical_call_sign" => "SAG1"
             }) =~ "already in use on this net by W2SAG"

      renamed =
        call!(ctx, "set_net_tactical_call_sign", %{
          "net_id" => net["id"],
          "call_sign" => "w2sag",
          "tactical_call_sign" => "SAG2"
        })

      assert renamed["id"] == checkin["id"]
      assert renamed["tactical_call_sign"] == "SAG2"

      cleared =
        call!(ctx, "set_net_tactical_call_sign", %{
          "net_id" => net["id"],
          "call_sign" => "W2SAG",
          "tactical_call_sign" => nil
        })

      assert is_nil(cleared["tactical_call_sign"])

      assert [_ncs, %{"call_sign" => "W2SAG", "tactical_call_sign" => nil}] =
               call!(ctx, "list_net_checkins", %{"net_id" => net["id"]})["checkins"]

      assert error!(ctx, "set_net_tactical_call_sign", %{
               "net_id" => net["id"],
               "call_sign" => "W2GONE",
               "tactical_call_sign" => "SAG1"
             }) =~ "no open check-in"

      call!(ctx, "end_net", %{"net_id" => net["id"]})

      assert error!(ctx, "set_net_tactical_call_sign", %{
               "net_id" => net["id"],
               "call_sign" => "W2SAG",
               "tactical_call_sign" => "SAG1"
             }) =~ "has ended"
    end

    test "an administrator plans them on an operation and members read the plan", %{
      member_ctx: member_ctx,
      admin_ctx: admin_ctx,
      member: member
    } do
      operation = McEmcommFixtures.operation_fixture()
      args = %{"operation_id" => operation.id, "member_id" => member.id}

      assert error!(member_ctx, "set_op_tactical_call_sign", %{}) =~ "administrator"

      plan =
        call!(admin_ctx, "set_op_tactical_call_sign", Map.put(args, "tactical_call_sign", "SAG1"))

      assert plan["tactical_call_signs"] == [
               %{
                 "member_id" => member.id,
                 "member_name" => member.name,
                 "call_sign" => "W2NET",
                 "tactical_call_sign" => "SAG1"
               }
             ]

      assert call!(member_ctx, "get_op", %{"operation_id" => operation.id})["tactical_call_signs"] ==
               plan["tactical_call_signs"]

      # The member takes the planned name when they check in to the operation's net.
      net =
        call!(member_ctx, "start_net", %{
          "aprs_keyword" => McEmcommFixtures.unique_aprs_keyword(),
          "operation_id" => operation.id
        })

      assert [%{"call_sign" => "W2NET", "tactical_call_sign" => "SAG1"}] =
               call!(member_ctx, "list_net_checkins", %{"net_id" => net["id"]})["checkins"]

      other = McEmcommFixtures.member_fixture()

      assert error!(admin_ctx, "set_op_tactical_call_sign", %{
               "operation_id" => operation.id,
               "member_id" => other.id,
               "tactical_call_sign" => "sag1"
             }) =~ "already assigned on this operation"

      pending = McEmcommFixtures.pending_member_fixture()

      assert error!(admin_ctx, "set_op_tactical_call_sign", %{
               "operation_id" => operation.id,
               "member_id" => pending.id,
               "tactical_call_sign" => "SAG3"
             }) =~ "approved member"

      assert call!(
               admin_ctx,
               "set_op_tactical_call_sign",
               Map.put(args, "tactical_call_sign", nil)
             )["tactical_call_signs"] == []
    end
  end

  describe "pagination" do
    test "list tools page with opaque cursors", %{member_ctx: ctx} do
      for i <- 1..55,
          do:
            McEmcommFixtures.asset_fixture(%{name: "Asset #{String.pad_leading("#{i}", 3, "0")}"})

      first = call!(ctx, "list_assets")
      assert length(first["assets"]) == 50
      assert is_binary(first["next_cursor"])

      second = call!(ctx, "list_assets", %{"cursor" => first["next_cursor"]})
      assert length(second["assets"]) == 5
      assert is_nil(second["next_cursor"])

      names = Enum.map(first["assets"] ++ second["assets"], & &1["name"])
      assert names == Enum.sort(names)
      assert error!(ctx, "list_assets", %{"cursor" => "junk"}) =~ "cursor"
    end
  end

  describe "operations" do
    test "members read, admins write", %{member_ctx: member_ctx, admin_ctx: admin_ctx} do
      assert error!(member_ctx, "create_op", %{}) =~ "administrator"

      op =
        call!(admin_ctx, "create_op", %{
          "title" => "Field Day",
          "starts_at" => "2026-06-27T18:00:00Z",
          "ends_at" => "2026-06-28T18:00:00Z",
          "visibility" => "public",
          "locations" => [
            %{
              "name" => "Park",
              "location" => %{"lat" => 43.1, "lng" => -77.6},
              "geofence_radius_m" => 300
            },
            %{"name" => "Lot", "location" => %{"lat" => 43.2, "lng" => -77.7}}
          ]
        })

      assert op["title"] == "Field Day"
      assert op["visibility"] == "public"

      assert Enum.map(op["locations"], & &1["name"]) == ["Park", "Lot"]
      assert Enum.map(op["locations"], & &1["geofence_radius_m"]) == [300, 500]

      fetched = call!(member_ctx, "get_op", %{"operation_id" => op["id"]})
      assert fetched["id"] == op["id"]
      assert length(fetched["locations"]) == 2

      updated =
        call!(admin_ctx, "update_op", %{"operation_id" => op["id"], "title" => "Field Day 2026"})

      assert updated["title"] == "Field Day 2026"

      added =
        call!(admin_ctx, "add_op_location", %{
          "operation_id" => op["id"],
          "name" => "Overflow",
          "location" => %{"lat" => 43.3, "lng" => -77.8}
        })

      assert added["name"] == "Overflow"
      assert added["geofence_radius_m"] == 500

      removed =
        call!(admin_ctx, "remove_op_location", %{
          "operation_id" => op["id"],
          "location_id" => added["id"]
        })

      assert removed["id"] == added["id"]

      assert error!(admin_ctx, "remove_op_location", %{
               "operation_id" => op["id"],
               "location_id" => added["id"]
             }) =~ "no location"

      listed = call!(member_ctx, "list_ops", %{"visibility" => "public"})
      assert Enum.any?(listed["operations"], &(&1["id"] == op["id"]))

      deleted = call!(admin_ctx, "delete_op", %{"operation_id" => op["id"]})
      assert deleted["id"] == op["id"]
      assert error!(member_ctx, "get_op", %{"operation_id" => op["id"]}) =~ "not found"
    end

    test "create_op validates its dates and window", %{admin_ctx: ctx} do
      assert error!(ctx, "create_op", %{
               "title" => "x",
               "starts_at" => "yesterday",
               "ends_at" => "2026-06-28T18:00:00Z",
               "locations" => [%{"location" => %{"lat" => 1, "lng" => 1}}]
             }) =~ "starts_at must be an ISO 8601"

      assert error!(ctx, "create_op", %{
               "title" => "x",
               "starts_at" => "2026-06-28T18:00:00Z",
               "ends_at" => "2026-06-27T18:00:00Z",
               "locations" => [%{"location" => %{"lat" => 1, "lng" => 1}}]
             }) =~ "ends_at must be after the start time"

      assert error!(ctx, "create_op", %{
               "title" => "x",
               "starts_at" => "2026-06-27T18:00:00Z",
               "ends_at" => "2026-06-28T18:00:00Z",
               "locations" => []
             }) =~ "at least one location"
    end

    test "rsvp_op records, replaces, and lists the caller's RSVP", %{
      member_ctx: ctx,
      member: member
    } do
      operation = McEmcommFixtures.operation_fixture()

      rsvp =
        call!(ctx, "rsvp_op", %{
          "operation_id" => operation.id,
          "response" => "yes",
          "note" => "arriving 1400"
        })

      assert rsvp["member_id"] == member.id
      assert rsvp["response"] == "yes"
      assert rsvp["note"] == "arriving 1400"

      assert call!(ctx, "rsvp_op", %{"operation_id" => operation.id, "response" => "maybe"})[
               "response"
             ] == "maybe"

      assert [%{"member_id" => id, "response" => "maybe", "note" => nil}] =
               call!(ctx, "list_op_rsvps", %{"operation_id" => operation.id})["rsvps"]

      assert id == member.id

      assert [%{"response" => "maybe"}] =
               call!(ctx, "get_op", %{"operation_id" => operation.id})["rsvps"]

      assert error!(ctx, "rsvp_op", %{"operation_id" => operation.id, "response" => "later"}) =~
               "Invalid arguments"

      assert Operations.list_attendance(operation.id) == []
    end

    test "rsvp_op refuses once the operation has ended", %{member_ctx: ctx} do
      now = DateTime.utc_now()

      ended =
        McEmcommFixtures.operation_fixture(%{
          "starts_at" => DateTime.add(now, -7200, :second),
          "ends_at" => DateTime.add(now, -3600, :second)
        })

      assert error!(ctx, "rsvp_op", %{"operation_id" => ended.id, "response" => "yes"}) =~
               "closed"

      assert call!(ctx, "list_op_rsvps", %{"operation_id" => ended.id})["rsvps"] == []
    end

    test "attendance is marked for the caller only, once", %{member_ctx: ctx, member: member} do
      operation = McEmcommFixtures.operation_fixture()
      marked = call!(ctx, "mark_op_attendance", %{"operation_id" => operation.id})
      assert marked["member_id"] == member.id
      assert marked["source"] == "manual"

      assert call!(ctx, "mark_op_attendance", %{"operation_id" => operation.id})["member_id"] ==
               member.id

      assert [%{"member_id" => id}] =
               call!(ctx, "list_op_attendance", %{"operation_id" => operation.id})["attendance"]

      assert id == member.id
      assert length(Operations.list_attendance(operation.id)) == 1
    end
  end

  describe "member directory" do
    test "any approved member searches approved members by name or call sign", ctx do
      other = McEmcommFixtures.member_fixture(%{name: "Blake Brown", call_sign: "W2BBB"})
      position = McEmcommFixtures.position_fixture()
      {:ok, _member} = Members.assign_position(other, position)

      {:ok, _member} =
        Members.update_profile(other, %{
          license_class: :general,
          qth_point: McEmcommFixtures.geo_point(-77.7, 43.2),
          qth_address: "1 Hidden Lane",
          emergency_contact_name: "Casey Contact",
          emergency_contact_phone: "585-555-0100"
        })

      McEmcommFixtures.pending_member_fixture(%{name: "Blake Pending"})

      assert %{"members" => [found], "total_count" => 1, "next_cursor" => nil} =
               call!(ctx.member_ctx, "search_members", %{"query" => "blake"})

      assert found == %{
               "id" => other.id,
               "name" => "Blake Brown",
               "call_sign" => "W2BBB",
               "email" => other.user.email,
               "license_class" => "general",
               "positions" => [position.name],
               "home_location" => %{"lat" => 43.2, "lng" => -77.7},
               "status" => "approved"
             }

      assert %{"members" => [%{"id" => id}]} =
               call!(ctx.member_ctx, "search_members", %{"query" => "w2bb"})

      assert id == other.id

      assert %{"members" => [%{"id" => ^id}]} =
               call!(ctx.member_ctx, "search_members", %{"query" => other.user.email})
    end

    test "lists every approved member without a query, in the order asked for", ctx do
      McEmcommFixtures.member_fixture(%{name: "Avery Adams", call_sign: "W2ZZZ"})

      by_name = call!(ctx.member_ctx, "search_members")
      assert Enum.map(by_name["members"], & &1["name"]) == ["Avery Adams", "Test Member"]
      assert by_name["total_count"] == 2

      by_call = call!(ctx.member_ctx, "search_members", %{"sort" => "call_sign"})
      assert Enum.map(by_call["members"], & &1["call_sign"]) == ["W2NET", "W2ZZZ"]
    end

    test "pages with a cursor", ctx do
      for n <- 10..60, do: McEmcommFixtures.member_fixture(%{name: "Pager #{n}"})

      first = call!(ctx.member_ctx, "search_members", %{"query" => "pager"})
      assert length(first["members"]) == 50
      assert first["total_count"] == 51
      assert is_binary(first["next_cursor"])

      second =
        call!(ctx.member_ctx, "search_members", %{
          "query" => "pager",
          "cursor" => first["next_cursor"]
        })

      assert Enum.map(second["members"], & &1["name"]) == ["Pager 60"]
      assert second["next_cursor"] == nil

      past = McEmcomm.MCP.Cursor.encode(100)

      assert %{"members" => [], "next_cursor" => nil} =
               call!(ctx.member_ctx, "search_members", %{"query" => "pager", "cursor" => past})

      for cursor <- ["nonsense", McEmcomm.MCP.Cursor.encode(7)] do
        assert error!(ctx.member_ctx, "search_members", %{"cursor" => cursor}) =~ "cursor"
      end
    end

    test "only administrators holding the membership scope list other statuses", ctx do
      pending = McEmcommFixtures.pending_member_fixture(%{name: "Parker Pending"})

      assert error!(ctx.member_ctx, "search_members", %{"status" => "pending"}) =~
               "administrators"

      narrow = context(ctx.admin, [Scopes.member()])
      assert error!(narrow, "search_members", %{"status" => "pending"}) =~ "administrators"
      assert %{"members" => [_member]} = call!(narrow, "search_members")

      assert %{"members" => [%{"id" => id, "status" => "pending"}]} =
               call!(ctx.admin_ctx, "search_members", %{"status" => "pending"})

      assert id == pending.id
    end

    test "a pending member cannot search the directory", _ctx do
      pending = McEmcommFixtures.pending_member_fixture()

      assert error!(context(pending.user, [Scopes.member()]), "search_members") =~
               "approved member"
    end
  end

  describe "membership" do
    test "admins approve, transition, list, and inspect members; members get a tool error", ctx do
      pending = McEmcommFixtures.pending_member_fixture(%{call_sign: "W2PEND"})

      assert error!(ctx.member_ctx, "list_pending_members") =~ "administrator"
      assert error!(ctx.member_ctx, "get_member", %{"member_id" => pending.id}) =~ "administrator"

      assert Enum.any?(
               call!(ctx.admin_ctx, "list_pending_members")["members"],
               &(&1["id"] == pending.id)
             )

      approved = call!(ctx.admin_ctx, "approve_member", %{"member_id" => pending.id})
      assert approved["status"] == "approved"

      assert error!(ctx.admin_ctx, "approve_member", %{"member_id" => pending.id}) =~
               "not allowed"

      assert error!(ctx.admin_ctx, "transition_member", %{
               "member_id" => pending.id,
               "to_status" => "inactive"
             }) =~
               "reason"

      inactive =
        call!(ctx.admin_ctx, "transition_member", %{
          "member_id" => pending.id,
          "to_status" => "inactive",
          "reason" => "Moved out of county"
        })

      assert inactive["status"] == "inactive"

      detail = call!(ctx.admin_ctx, "get_member", %{"member_id" => pending.id})

      assert Enum.map(detail["audit"], &{&1["from_status"], &1["to_status"]}) == [
               {"approved", "inactive"},
               {"pending", "approved"}
             ]

      assert [%{"reason" => "Moved out of county"} | _] = detail["audit"]

      listed = call!(ctx.admin_ctx, "search_members", %{"status" => "inactive"})
      assert Enum.map(listed["members"], & &1["id"]) == [pending.id]
    end

    test "list_members is gone; search_members replaced it", ctx do
      assert {:error, :unknown_tool} = Registry.call("list_members", %{}, ctx.admin_ctx)
    end

    test "admins invite a member by email, who is approved at once", ctx do
      args = %{"email" => "invitee@example.com", "name" => "Ivy Invitee", "call_sign" => "w2inv"}

      assert error!(ctx.member_ctx, "invite_member", args) =~ "administrator"
      assert is_nil(McEmcomm.Accounts.get_user_by_email("invitee@example.com"))

      invited = call!(ctx.admin_ctx, "invite_member", args)
      assert invited["status"] == "approved"
      assert invited["call_sign"] == "W2INV"

      detail = call!(ctx.admin_ctx, "get_member", %{"member_id" => invited["id"]})

      assert [%{"from_status" => "pending", "to_status" => "approved"}] = detail["audit"]

      assert error!(ctx.admin_ctx, "invite_member", args) =~ "email has already been taken"

      pending = McEmcommFixtures.pending_member_fixture(%{call_sign: "W2PEND"})

      approved =
        call!(ctx.admin_ctx, "invite_member", %{"email" => pending.user.email, "name" => "X"})

      assert approved["id"] == pending.id
      assert approved["status"] == "approved"
      assert approved["call_sign"] == "W2PEND"
    end

    test "admins correct the email and call sign of an account not in use", ctx do
      pending = McEmcommFixtures.pending_member_fixture(%{call_sign: "W2TYPO"})
      args = %{"member_id" => pending.id, "email" => "right@example.com", "call_sign" => "w2ok"}

      assert error!(ctx.member_ctx, "correct_member_account", args) =~ "administrator"

      assert %{"email" => "right@example.com", "call_sign" => "W2OK", "status" => "pending"} =
               call!(ctx.admin_ctx, "correct_member_account", args)

      assert %{"email" => "right@example.com", "call_sign" => nil} =
               call!(ctx.admin_ctx, "correct_member_account", %{
                 "member_id" => pending.id,
                 "call_sign" => ""
               })

      assert error!(ctx.admin_ctx, "correct_member_account", %{"member_id" => pending.id}) =~
               "Send the email"

      assert error!(ctx.admin_ctx, "correct_member_account", %{
               args
               | "member_id" => ctx.member.id
             }) =~
               "cannot be corrected"
    end

    test "the admin view carries the emergency contact and home location", ctx do
      {:ok, member} =
        Members.update_profile(ctx.member, %{
          qth_address: "1 Main St",
          qth_point: McEmcommFixtures.geo_point(),
          emergency_contact_name: "Pat Example",
          emergency_contact_phone: "555-0100"
        })

      detail = call!(ctx.admin_ctx, "get_member", %{"member_id" => member.id})
      assert detail["qth_address"] == "1 Main St"
      assert detail["qth"]["lat"] == 43.1566

      assert detail["emergency_contact"] == %{
               "name" => "Pat Example",
               "phone" => "555-0100",
               "relation" => nil
             }
    end
  end

  describe "profile" do
    test "get_my_profile and update_my_profile act on the caller only", %{
      member_ctx: ctx,
      member: member
    } do
      profile = call!(ctx, "get_my_profile")
      assert profile["member_id"] == member.id
      assert profile["call_sign"] == "W2NET"
      assert profile["admin"] == false
      assert profile["capabilities"] == []

      capability = McEmcommFixtures.capability_fixture(%{name: "HF voice"})

      {:ok, _} =
        McEmcomm.Capabilities.add_member_capability(%{
          member_id: member.id,
          capability_id: capability.id
        })

      updated =
        call!(ctx, "update_my_profile", %{
          "name" => "New Name",
          "license_class" => "general",
          "qth" => %{"lat" => 43.2, "lng" => -77.7},
          "emergency_contact_name" => "Pat",
          "emergency_contact_phone" => "555-0100"
        })

      assert updated["name"] == "New Name"
      assert updated["license_class"] == "general"
      assert updated["qth"] == %{"lat" => 43.2, "lng" => -77.7}
      assert updated["emergency_contact"]["name"] == "Pat"
      assert updated["capabilities"] == [%{"id" => capability.id, "name" => "HF voice"}]

      assert error!(ctx, "update_my_profile", %{"emergency_contact_relation" => "Spouse"}) =~
               "emergency_contact_name"

      assert error!(ctx, "update_my_profile", %{"bogus" => 1}) =~ "not a recognized property"
    end

    test "a pending member reads and updates their own profile and stays pending" do
      pending = McEmcommFixtures.pending_member_fixture()
      ctx = context(pending.user)

      assert %{"status" => "pending"} = call!(ctx, "get_my_profile")

      updated =
        call!(ctx, "update_my_profile", %{"name" => "New Name", "call_sign" => "w2pnd"})

      assert %{"name" => "New Name", "call_sign" => "W2PND", "status" => "pending"} = updated
      assert %{status: :pending, call_sign: "W2PND"} = Members.get_member!(pending.id)
    end

    test "a rejected or deactivated member can neither read nor update theirs", %{admin: admin} do
      rejected = McEmcommFixtures.pending_member_fixture()
      inactive = McEmcommFixtures.member_fixture()
      {:ok, _} = Members.transition_status(rejected, :rejected, admin, "No")
      {:ok, _} = Members.transition_status(inactive, :inactive, admin, "Left")

      for member <- [rejected, inactive] do
        ctx = context(member.user, Scopes.all())
        assert error!(ctx, "get_my_profile") =~ "waiting for approval"
        assert error!(ctx, "update_my_profile", %{"name" => "X"}) =~ "waiting for approval"
        assert Members.get_member!(member.id).name == member.name
      end
    end

    test "an admin without a profile is told to register one", %{admin_ctx: ctx} do
      assert error!(ctx, "get_my_profile") =~ "no member profile"
    end
  end

  describe "equipment and catalogs" do
    test "members read; only admins write; sightings use the member projection", ctx do
      asset = McEmcommFixtures.asset_fixture(%{name: "Go Kit"})
      retired = McEmcommFixtures.asset_fixture(%{name: "Old Radio", active: false})

      {:ok, sighting} =
        McEmcomm.Sightings.record_visit(McEmcomm.AccountsFixtures.user_fixture(), %{
          asset_id: asset.id,
          session_token: "tok",
          visited_at: DateTime.utc_now(),
          remote_ip: "203.0.113.1",
          user_agent: "Mozilla/5.0"
        })

      submitter = McEmcommFixtures.member_fixture(%{call_sign: "W2SEE"})

      {:ok, _} =
        McEmcomm.Sightings.submit(sighting, %{"note" => "at the EOC"}, current_member: submitter)

      listed = call!(ctx.member_ctx, "list_assets")
      assert Enum.map(listed["assets"], & &1["name"]) == ["Go Kit"]

      assert call!(ctx.admin_ctx, "list_assets", %{"include_inactive" => true})["assets"]
             |> length() == 2

      assert call!(ctx.member_ctx, "list_assets", %{"include_inactive" => true})["assets"]
             |> length() == 1

      detail = call!(ctx.member_ctx, "get_asset", %{"public_id" => asset.public_id})
      assert detail["id"] == asset.id
      assert detail["sighting_url"] =~ "/a/#{asset.public_id}/s"
      assert [%{"call_sign" => "W2SEE", "note" => "at the EOC"} = seen] = detail["sightings"]
      refute Map.has_key?(seen, "remote_ip")
      refute Map.has_key?(seen, "user_agent")

      assert Map.keys(seen) |> Enum.sort() ==
               ~w(call_sign claimed_responsibility email id note operation_id submitted_at verified)

      assert seen["email"] == submitter.user.email

      # Approval is read now, not when the sighting was made, and applies to admins too.
      submitter |> Ecto.Changeset.change(status: :inactive) |> McEmcomm.Repo.update!()

      for ctx <- [ctx.member_ctx, ctx.admin_ctx] do
        detail = call!(ctx, "get_asset", %{"public_id" => asset.public_id})

        assert [%{"email" => nil, "call_sign" => nil, "note" => "at the EOC"}] =
                 detail["sightings"]
      end

      assert error!(ctx.member_ctx, "create_asset", %{"name" => "x"}) =~ "administrator"
      created = call!(ctx.admin_ctx, "create_asset", %{"name" => "Trailer"})
      assert created["public_id"] =~ ~r/^[0-9A-HJKMNP-TV-Z]{6}$/

      assert call!(ctx.admin_ctx, "update_asset", %{"asset_id" => retired.id, "active" => true})[
               "active"
             ]

      assert error!(ctx.member_ctx, "get_asset", %{"public_id" => "ZZZZZZ"}) =~ "No asset"
    end

    test "catalog items, locations, and documents", ctx do
      course =
        call!(ctx.admin_ctx, "create_catalog_item", %{
          "kind" => "course",
          "name" => "AUXCOMM",
          "code" => "AUXC"
        })

      assert course["kind"] == "course"

      cert =
        call!(ctx.admin_ctx, "create_catalog_item", %{
          "kind" => "certification",
          "name" => "AUXC",
          "prerequisite_course_id" => course["id"],
          "requires_task_book" => true
        })

      assert cert["prerequisite_course_id"] == course["id"]

      assert error!(ctx.admin_ctx, "create_catalog_item", %{
               "kind" => "course",
               "name" => "AUXCOMM"
             }) =~ "taken"

      assert error!(ctx.member_ctx, "create_catalog_item", %{"kind" => "course", "name" => "x"}) =~
               "administrator"

      hidden =
        call!(ctx.admin_ctx, "update_catalog_item", %{
          "kind" => "course",
          "id" => course["id"],
          "active" => false
        })

      refute hidden["active"]
      assert call!(ctx.member_ctx, "list_catalog", %{"kind" => "course"})["items"] == []

      assert call!(ctx.admin_ctx, "list_catalog", %{
               "kind" => "course",
               "include_inactive" => true
             })["items"]
             |> length() == 1

      assert error!(ctx.admin_ctx, "update_catalog_item", %{"kind" => "course", "id" => 999_999}) =~
               "not found"

      loc =
        call!(ctx.admin_ctx, "create_location", %{
          "name" => "NE",
          "location" => %{"lat" => 43.2, "lng" => -77.5}
        })

      moved =
        call!(ctx.admin_ctx, "update_location", %{
          "location_id" => loc["id"],
          "location" => %{"lat" => 43.3, "lng" => -77.4}
        })

      assert moved["location"] == %{"lat" => 43.3, "lng" => -77.4}
      assert [%{"name" => "NE"}] = call!(ctx.member_ctx, "list_locations")["locations"]

      McEmcommFixtures.document_fixture(%{title: "Members Handbook", members_only: true})
      McEmcommFixtures.document_fixture(%{title: "Retired", active: false})

      assert [%{"title" => "Members Handbook", "members_only" => true}] =
               call!(ctx.member_ctx, "list_documents")["documents"]
    end
  end

  describe "scope enforcement" do
    test "a token lacking a scope the role could hold is a step-up, not a tool error", %{
      member: member
    } do
      narrow = context(member.user, ["emcomm:member"])

      assert Registry.call("list_ops", %{}, narrow) ==
               {:error, {:insufficient_scope, "emcomm:operations"}}

      assert {:ok, %{"isError" => false}} = Registry.call("list_active_nets", %{}, narrow)
    end

    test "every tool but their own profile denies a pending member" do
      pending = McEmcommFixtures.pending_member_fixture()
      ctx = context(pending.user, Scopes.all())

      for tool <- Registry.all(), tool.required_role() != :pending do
        {:ok, %{"isError" => true, "content" => [%{"text" => text}]}} =
          Registry.call(tool.name(), %{}, ctx)

        assert text =~ "approved member" or text =~ "administrator", tool.name()
      end
    end

    test "every tool denies an account without a membership" do
      ctx = context(McEmcomm.AccountsFixtures.user_fixture(), Scopes.all())

      for tool <- Registry.all() do
        {:ok, %{"isError" => true, "content" => [%{"text" => text}]}} =
          Registry.call(tool.name(), %{}, ctx)

        assert text =~ "approved member" or text =~ "administrator", tool.name()
      end
    end

    test "an unknown tool is a protocol error", %{member_ctx: ctx} do
      assert Registry.call("nope", %{}, ctx) == {:error, :unknown_tool}
    end

    test "every admin tool denies an approved member even with every scope", %{member: member} do
      ctx = context(member.user, Scopes.all())

      for tool <- Registry.all(), tool.required_role() == :admin do
        {:ok, %{"isError" => true, "content" => [%{"text" => text}]}} =
          Registry.call(tool.name(), %{}, ctx)

        assert text =~ "administrator", tool.name()
      end
    end

    test "every tool's declared scope is one the server issues and names are within limits" do
      for tool <- Registry.all() do
        assert tool.required_scope() in Scopes.all()
        assert tool.required_role() in [:pending, :member, :admin]
        assert String.length(tool.name()) <= 30
      end

      assert Registry.all() |> Enum.map(& &1.name()) |> Enum.uniq() |> length() ==
               length(Registry.all())
    end
  end

  test "Net.check_in/2 honours idempotency_key without an MCP context" do
    member = McEmcommFixtures.member_fixture()
    session = McEmcommFixtures.net_session_fixture(member)
    attrs = %{"call_sign" => "W2DUP", "idempotency_key" => "k"}
    {:ok, first} = Net.check_in(session, attrs)
    {:ok, second} = Net.check_in(session, attrs)
    assert second.id == first.id
  end
end
