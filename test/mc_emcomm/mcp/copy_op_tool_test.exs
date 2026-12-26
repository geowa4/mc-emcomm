defmodule McEmcomm.MCP.CopyOpToolTest do
  @moduledoc """
  `copy_op`, driven through the registry: what an operation copy carries over
  and what it refuses (§9.12, §31, §33).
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
    scope = McEmcommFixtures.admin_scope_fixture()

    ctx = %Context{
      scope: scope,
      scopes: Scopes.permitted_for(scope),
      client_id: "test-client",
      token_id: System.unique_integer([:positive])
    }

    source =
      McEmcommFixtures.operation_fixture(
        %{"title" => "Field Day", "description" => "Annual", "visibility" => "public"},
        %{"name" => "HQ", "geofence_radius_m" => 250, "notes" => "Gate B"}
      )

    args = %{
      "operation_id" => source.id,
      "starts_at" => "2027-06-26T14:00:00-04:00",
      "ends_at" => "2027-06-27T14:00:00-04:00"
    }

    %{ctx: ctx, source: source, args: args}
  end

  defp call!(ctx, args) do
    {:ok, %{"isError" => false, "structuredContent" => structured}} =
      Registry.call("copy_op", args, ctx)

    structured
  end

  defp error!(ctx, args) do
    {:ok, %{"isError" => true, "content" => [%{"text" => text}]}} =
      Registry.call("copy_op", args, ctx)

    text
  end

  defp operation_count, do: length(Operations.list_operations())

  test "copies locations, attachments, and routes into the new window", context do
    %{ctx: ctx, source: source, args: args} = context

    course = McEmcommFixtures.operation_attachment_fixture(source)

    expect(StorageMock, :get_object, fn _key ->
      {:ok, McEmcommFixtures.gpx_fixture("charity_ride.gpx")}
    end)

    {:ok, %{routes: source_routes}} = Operations.import_gpx(course)

    member = McEmcommFixtures.member_fixture(%{status: :approved})
    {:ok, _} = Operations.set_tactical_call_sign(source, member.id, "SAG1")

    course_key = course.key
    expect(StorageMock, :copy_object, fn ^course_key, _new_key -> :ok end)

    copy = call!(ctx, args)

    assert copy["id"] != source.id
    assert copy["title"] == "Field Day"
    assert copy["description"] == "Annual"
    assert copy["visibility"] == "public"
    assert copy["starts_at"] == "2027-06-26T18:00:00Z"
    assert copy["ends_at"] == "2027-06-27T18:00:00Z"
    assert copy["tactical_call_signs"] == []
    assert copy["rsvps"] == []

    assert [%{"name" => "HQ", "geofence_radius_m" => 250, "notes" => "Gate B"}] =
             copy["locations"]

    assert [%{"filename" => "course.gpx", "description" => "Course"}] = copy["attachments"]

    stored = Operations.get_operation!(copy["id"])
    assert stored.created_by_id == ctx.scope.user.id
    assert [attachment] = stored.attachments
    assert attachment.key != course.key
    assert attachment.uploaded_by_id == ctx.scope.user.id
    assert Enum.map(stored.routes, & &1.name) == Enum.map(source_routes, & &1.name)
    assert Enum.all?(stored.routes, &(&1.attachment_id == attachment.id))
  end

  test "title, description, and visibility can be replaced", %{ctx: ctx, args: args} do
    copy =
      call!(
        ctx,
        Map.merge(args, %{
          "title" => "Field Day 2027",
          "description" => "",
          "visibility" => "members"
        })
      )

    assert copy["title"] == "Field Day 2027"
    assert copy["description"] == nil
    assert copy["visibility"] == "members"
  end

  test "requires the copy's own window", %{ctx: ctx, args: args} do
    for field <- ~w(starts_at ends_at) do
      assert error!(ctx, Map.delete(args, field)) =~ field
      assert error!(ctx, Map.put(args, field, "next Saturday")) =~ "#{field} must be an ISO 8601"
    end

    assert error!(ctx, Map.put(args, "ends_at", args["starts_at"])) =~
             "ends_at must be after the start time"

    assert operation_count() == 1
  end

  test "an unknown operation is not found", %{ctx: ctx, args: args} do
    assert error!(ctx, %{args | "operation_id" => 999_999_999}) ==
             "Operation 999999999 was not found."

    assert operation_count() == 1
  end

  test "is for administrators only", %{args: args} do
    member = McEmcommFixtures.member_fixture(%{status: :approved})
    scope = McEmcomm.Accounts.Scope.for_user(McEmcomm.Accounts.get_user!(member.user_id))

    ctx = %Context{
      scope: scope,
      scopes: Scopes.all(),
      client_id: "test-client",
      token_id: System.unique_integer([:positive])
    }

    assert error!(ctx, args) =~ "administrator"
    assert operation_count() == 1
  end

  test "an admin token without the operations scope must step up", %{ctx: ctx, args: args} do
    ctx = %{ctx | scopes: [Scopes.member()]}

    assert Registry.call("copy_op", args, ctx) ==
             {:error, {:insufficient_scope, Scopes.operations()}}

    assert operation_count() == 1
  end
end
