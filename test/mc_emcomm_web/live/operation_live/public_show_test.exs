defmodule McEmcommWeb.OperationLive.PublicShowTest do
  use McEmcommWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias McEmcomm.McEmcommFixtures

  test "shows a public operation's summary", %{conn: conn} do
    operation =
      McEmcommFixtures.operation_fixture(%{
        "title" => "Open Drill",
        "description" => "Come one come all",
        "visibility" => "public"
      })

    {:ok, _lv, html} = live(conn, ~p"/operations/#{operation.id}")

    assert html =~ "Open Drill"
    assert html =~ "Come one come all"
  end

  test "links everyone to the member view, by way of login when needed", %{conn: conn} do
    operation = McEmcommFixtures.operation_fixture(%{"visibility" => "public"})
    member_path = ~p"/app/operations/#{operation.id}"
    %{conn: member_conn} = register_and_log_in_user(%{conn: conn})

    for conn <- [conn, member_conn] do
      {:ok, lv, _html} = live(conn, ~p"/operations/#{operation.id}")
      assert has_element?(lv, "#member-view-link[href='#{member_path}']", "Member View")
    end

    conn = get(conn, member_path)
    assert redirected_to(conn) == ~p"/users/log-in"
    assert get_session(conn, :user_return_to) == member_path
  end

  test "routes stay members-only: the public page draws no map and lists no routes (§31)",
       %{conn: conn} do
    operation = McEmcommFixtures.operation_fixture(%{"visibility" => "public"})
    attachment = McEmcommFixtures.operation_attachment_fixture(operation)

    Mox.expect(McEmcomm.StorageMock, :get_object, fn _key ->
      {:ok, McEmcommFixtures.gpx_fixture("charity_ride.gpx")}
    end)

    {:ok, %{routes: [_ | _]}} = McEmcomm.Operations.import_gpx(attachment)
    {:ok, lv, _html} = live(conn, ~p"/operations/#{operation.id}")

    refute has_element?(lv, "#operation-routes")
    refute has_element?(lv, "[data-routes]")
    refute has_element?(lv, "#main-content", "25 Mile Loop")
  end

  test "redirects away from a members-only operation", %{conn: conn} do
    operation = McEmcommFixtures.operation_fixture(%{"visibility" => "members"})

    assert {:error, {:live_redirect, %{to: "/operations"}}} =
             live(conn, ~p"/operations/#{operation.id}")
  end

  test "redirects away from a nonexistent operation", %{conn: conn} do
    assert {:error, {:live_redirect, %{to: "/operations"}}} = live(conn, ~p"/operations/999999")
  end

  test "answers every id that isn't a public operation alike (§9.12)", %{conn: conn} do
    hidden = McEmcommFixtures.operation_fixture(%{"visibility" => "members"})
    expected = live(conn, ~p"/operations/#{hidden.id}")

    assert {:error, {:live_redirect, %{to: "/operations", flash: flash}}} = expected
    assert flash["error"] == "That operation isn't public."

    for id <- ["999999", "abc", "1abc", "1.5", "99999999999999999999"] do
      assert {:error, {:live_redirect, %{to: "/operations", flash: other}}} =
               live(conn, ~p"/operations/#{id}")

      assert other == flash, "a different answer for #{inspect(id)}"
    end
  end
end
