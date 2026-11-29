defmodule McEmcommWeb.Plugs.RecordSightingTest do
  use McEmcommWeb.ConnCase, async: true

  alias McEmcomm.AccountsFixtures
  alias McEmcomm.McEmcommFixtures
  alias McEmcomm.Sightings

  test "a logged-in visitor's scan records a sighting naming their account", %{conn: conn} do
    asset = McEmcommFixtures.asset_fixture()
    user = AccountsFixtures.user_fixture()

    conn =
      conn
      |> log_in_user(user)
      |> put_req_header("user-agent", "TestBrowser/1.0")
      |> get(~p"/a/#{asset.public_id}/s")

    assert html_response(conn, 200)
    assert [sighting] = Sightings.list_for_asset_admin_view(asset.id)
    assert sighting.user_id == user.id
    assert sighting.user_agent == "TestBrowser/1.0"
  end

  test "an anonymous scan records nothing and is sent to log in, then back", %{conn: conn} do
    asset = McEmcommFixtures.asset_fixture()
    path = ~p"/a/#{asset.public_id}/s"

    conn = get(conn, path)

    assert redirected_to(conn) == ~p"/users/log-in"
    assert get_session(conn, :user_return_to) == path
    assert get_resp_header(conn, "x-robots-tag") == ["noindex, nofollow"]
    assert Sightings.list_for_asset_admin_view(asset.id) == []
  end

  test "a retired asset records nothing", %{conn: conn} do
    asset = McEmcommFixtures.asset_fixture(%{active: false})

    conn
    |> log_in_user(AccountsFixtures.user_fixture())
    |> get(~p"/a/#{asset.public_id}/s")

    assert Sightings.list_for_asset_admin_view(asset.id) == []
  end
end
