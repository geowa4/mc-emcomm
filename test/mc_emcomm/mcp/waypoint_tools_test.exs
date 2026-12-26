defmodule McEmcomm.MCP.WaypointToolsTest do
  @moduledoc """
  The tools that offer a GPX attachment's waypoints and add the chosen ones as
  operation locations (§31), driven through the registry.
  """
  use McEmcomm.DataCase, async: true

  import Mox

  alias McEmcomm.McEmcommFixtures
  alias McEmcomm.MCP.Context
  alias McEmcomm.MCP.Tools.Registry
  alias McEmcomm.OAuth.Scopes
  alias McEmcomm.Operations
  alias McEmcomm.StorageMock

  setup :verify_on_exit!

  setup do
    operation = McEmcommFixtures.operation_fixture()
    attachment = McEmcommFixtures.operation_attachment_fixture(operation)
    scope = McEmcommFixtures.admin_scope_fixture()

    ctx = %Context{
      scope: scope,
      scopes: Scopes.permitted_for(scope),
      client_id: "test-client",
      token_id: System.unique_integer([:positive])
    }

    args = %{"operation_id" => operation.id, "attachment_id" => attachment.id}
    %{ctx: ctx, operation: operation, args: args}
  end

  defp call!(ctx, name, args) do
    {:ok, %{"isError" => false, "structuredContent" => structured}} =
      Registry.call(name, args, ctx)

    structured
  end

  defp error!(ctx, name, args) do
    {:ok, %{"isError" => true, "content" => [%{"text" => text}]}} =
      Registry.call(name, args, ctx)

    text
  end

  defp stored(contents, times \\ 1),
    do: expect(StorageMock, :get_object, times, fn _key -> {:ok, contents} end)

  defp ride, do: McEmcommFixtures.gpx_fixture("charity_ride.gpx")

  defp location_names(operation),
    do: Enum.map(Operations.get_operation!(operation.id).locations, & &1.name)

  test "lists the waypoints without importing them", %{ctx: ctx, operation: op, args: args} do
    stored(ride())

    assert %{"waypoints" => [start, stop, unnamed], "next_cursor" => nil} =
             call!(ctx, "list_op_waypoints", args)

    assert start == %{
             "name" => "Start / Finish",
             "location" => %{"lat" => 43.258, "lng" => -77.602},
             "description" => "Registration tent & net control",
             "already_added" => false
           }

    assert %{"name" => "Rest Stop 1", "description" => nil} = stop
    assert unnamed["name"] == "Waypoint 3"
    assert location_names(op) == ["Primary Site"]
    assert Operations.get_operation!(op.id).routes == []
  end

  test "waypoints are paged with a cursor", %{ctx: ctx, args: args} do
    stored("<gpx>#{for _ <- 1..51, do: ~s(<wpt lat="43.1" lon="-77.6"/>)}</gpx>", 2)

    first = call!(ctx, "list_op_waypoints", args)
    assert length(first["waypoints"]) == 50

    assert %{"waypoints" => [%{"name" => "Waypoint 51"}], "next_cursor" => nil} =
             call!(ctx, "list_op_waypoints", Map.put(args, "cursor", first["next_cursor"]))
  end

  test "adds only the named waypoints, once", %{ctx: ctx, operation: op, args: args} do
    stored(ride(), 4)
    names = ["Rest Stop 1", "Start / Finish", "Rest Stop 1"]
    import_args = Map.merge(args, %{"names" => names, "geofence_radius_m" => 150})

    assert %{"added" => 2, "skipped" => 0, "locations" => [_primary, start, stop]} =
             call!(ctx, "import_op_waypoints", import_args)

    assert %{
             "name" => "Start / Finish",
             "notes" => "Registration tent & net control",
             "geofence_radius_m" => 150,
             "position" => 1
           } = start

    assert stop["name"] == "Rest Stop 1"

    assert %{"added" => 0, "skipped" => 2} = call!(ctx, "import_op_waypoints", import_args)

    assert [true, true, false] =
             Enum.map(call!(ctx, "list_op_waypoints", args)["waypoints"], & &1["already_added"])

    default = Map.put(args, "names", ["Waypoint 3"])

    assert %{"geofence_radius_m" => 500} =
             List.last(call!(ctx, "import_op_waypoints", default)["locations"])

    assert location_names(op) == ["Primary Site", "Start / Finish", "Rest Stop 1", "Waypoint 3"]
  end

  test "a name the file does not have adds nothing", %{ctx: ctx, operation: op, args: args} do
    stored(ride())
    names = ["Rest Stop 1", "Rest Stop 9"]
    message = error!(ctx, "import_op_waypoints", Map.put(args, "names", names))

    assert message =~ ~s(no waypoint named "Rest Stop 9", so)
    assert location_names(op) == ["Primary Site"]
  end

  test "the caller has to choose, within the limit", %{ctx: ctx, args: args} do
    too_many = Enum.map(1..101, &"Waypoint #{&1}")

    for bad <- [args, Map.put(args, "names", []), Map.put(args, "names", too_many)] do
      assert error!(ctx, "import_op_waypoints", bad) =~ "names"
    end

    radius = Map.merge(args, %{"names" => ["Rest Stop 1"], "geofence_radius_m" => 0})
    assert error!(ctx, "import_op_waypoints", radius) =~ "geofence_radius_m"
  end

  test "both refuse an attachment they cannot read waypoints from", %{
    ctx: ctx,
    operation: op,
    args: args
  } do
    other = McEmcommFixtures.operation_fixture()
    pdf = McEmcommFixtures.operation_attachment_fixture(op, %{filename: "plan.pdf"})

    for tool <- ["list_op_waypoints", "import_op_waypoints"] do
      args = if tool == "import_op_waypoints", do: Map.put(args, "names", ["A"]), else: args

      assert error!(ctx, tool, %{args | "operation_id" => 999_999_999}) =~ "not found"
      assert error!(ctx, tool, %{args | "operation_id" => other.id}) =~ "no attachment"
      # Refused by its name: the file is not fetched.
      assert error!(ctx, tool, %{args | "attachment_id" => pdf.id}) =~ "plan.pdf is not a GPX"

      stored("<html>not gpx</html>")
      assert error!(ctx, tool, args) =~ "course.gpx is not a GPX"

      expect(StorageMock, :get_object, fn _key -> {:error, {:http_status, 404}} end)
      assert error!(ctx, tool, args) =~ "could not be read from storage"
    end
  end
end
