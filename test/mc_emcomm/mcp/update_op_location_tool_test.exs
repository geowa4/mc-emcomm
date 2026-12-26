defmodule McEmcomm.MCP.UpdateOpLocationToolTest do
  @moduledoc "The tool that edits an operation location in place (§28)."
  use McEmcomm.DataCase, async: true

  alias McEmcomm.McEmcommFixtures
  alias McEmcomm.MCP.Context
  alias McEmcomm.MCP.Tools.Registry
  alias McEmcomm.OAuth.Scopes
  alias McEmcomm.Operations

  setup do
    operation = McEmcommFixtures.operation_fixture()
    [location] = Operations.get_operation!(operation.id).locations
    ctx = context(McEmcommFixtures.admin_scope_fixture())
    args = %{"operation_id" => operation.id, "location_id" => location.id}
    %{ctx: ctx, operation: operation, location: location, args: args}
  end

  defp context(scope, scopes \\ nil) do
    %Context{
      scope: scope,
      scopes: scopes || Scopes.permitted_for(scope),
      client_id: "test-client",
      token_id: System.unique_integer([:positive])
    }
  end

  defp call(ctx, args), do: Registry.call("update_op_location", args, ctx)

  defp call!(ctx, args) do
    {:ok, %{"isError" => false, "structuredContent" => structured}} = call(ctx, args)
    structured
  end

  defp error!(ctx, args) do
    {:ok, %{"isError" => true, "content" => [%{"text" => text}]}} = call(ctx, args)
    text
  end

  defp locations(operation), do: Operations.get_operation!(operation.id).locations

  test "changes name, point, radius, notes, and position, keeping the id", %{
    ctx: ctx,
    operation: op,
    location: location,
    args: args
  } do
    updated =
      call!(
        ctx,
        Map.merge(args, %{
          "name" => "Checkpoint Alpha",
          "location" => %{"lat" => 43.3, "lng" => -77.8},
          "geofence_radius_m" => 150,
          "notes" => "North lot",
          "position" => 2
        })
      )

    assert updated == %{
             "id" => location.id,
             "name" => "Checkpoint Alpha",
             "location" => %{"lat" => 43.3, "lng" => -77.8},
             "geofence_radius_m" => 150,
             "notes" => "North lot",
             "position" => 2
           }

    assert [%{id: id, name: "Checkpoint Alpha"}] = locations(op)
    assert id == location.id
  end

  test "changes only the fields sent, and an empty string clears the notes", %{
    ctx: ctx,
    location: location,
    args: args
  } do
    call!(ctx, Map.put(args, "notes", "North lot"))
    updated = call!(ctx, Map.put(args, "geofence_radius_m", 75))

    assert %{"geofence_radius_m" => 75, "notes" => "North lot"} = updated
    assert updated["name"] == location.name
    {lng, lat} = location.point.coordinates
    assert updated["location"] == %{"lat" => lat, "lng" => lng}

    assert %{"notes" => nil} = call!(ctx, Map.put(args, "notes", ""))
  end

  test "refuses a name the operation already uses, and a blank one", %{
    ctx: ctx,
    operation: op,
    location: location,
    args: args
  } do
    {:ok, _other} =
      Operations.create_operation_location(%{
        "operation_id" => op.id,
        "name" => "Overflow",
        "point" => location.point
      })

    assert error!(ctx, Map.put(args, "name", "Overflow")) =~ "already used on this operation"
    assert error!(ctx, Map.put(args, "name", "   ")) =~ "name can't be blank"
    assert Enum.find(locations(op), &(&1.id == location.id)).name == location.name

    # Its own name is not a duplicate.
    assert call!(ctx, Map.put(args, "name", location.name))["id"] == location.id
  end

  test "refuses a radius below one meter and numbers too large to store", %{ctx: ctx, args: args} do
    assert error!(ctx, Map.put(args, "geofence_radius_m", 0)) =~ "Invalid arguments"

    for field <- ~w(geofence_radius_m position) do
      assert error!(ctx, Map.put(args, field, 99_999_999_999)) =~ "Invalid arguments"
    end
  end

  test "refuses unknown ids and another operation's location", %{ctx: ctx, args: args} do
    assert error!(ctx, %{args | "operation_id" => 999_999_999}) =~
             "Operation 999999999 was not found"

    assert error!(ctx, %{args | "location_id" => 999_999_999}) =~ "has no location 999999999"

    other = McEmcommFixtures.operation_fixture()
    [foreign] = locations(other)

    assert error!(ctx, Map.merge(args, %{"location_id" => foreign.id, "name" => "Taken"})) =~
             "has no location"

    assert [%{name: name}] = locations(other)
    assert name == foreign.name
  end

  test "the context never moves a location to another operation", %{
    operation: op,
    location: location
  } do
    other = McEmcommFixtures.operation_fixture()

    assert {:ok, updated} =
             Operations.update_operation_location(location, %{"operation_id" => other.id})

    assert updated.operation_id == op.id
  end

  test "is denied to a member and to a token without the operations scope", %{
    operation: op,
    location: location,
    args: args
  } do
    args = Map.put(args, "name", "Renamed")
    member = context(McEmcommFixtures.member_scope_fixture())
    assert error!(member, args) =~ "administrator"

    admin = McEmcommFixtures.admin_scope_fixture()
    narrow = context(admin, [Scopes.member()])
    assert {:error, {:insufficient_scope, "emcomm:operations"}} = call(narrow, args)

    assert [%{name: name}] = locations(op)
    assert name == location.name
  end
end
