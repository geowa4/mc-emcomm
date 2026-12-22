defmodule McEmcommWeb.SightingLive.ShowTest do
  use McEmcommWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias McEmcomm.AccountsFixtures
  alias McEmcomm.McEmcommFixtures
  alias McEmcomm.Operations
  alias McEmcomm.Sightings

  test "an anonymous visitor is sent to log in", %{conn: conn} do
    asset = McEmcommFixtures.asset_fixture()

    assert {:error, {:redirect, %{to: "/users/log-in"}}} =
             live(conn, ~p"/a/#{asset.public_id}/s")

    assert Sightings.list_for_asset_admin_view(asset.id) == []
  end

  test "renders only the asset image, name, and form", %{conn: conn} do
    asset = McEmcommFixtures.asset_fixture(%{name: "Field Go-Kit"})

    {:ok, lv, html} =
      conn
      |> log_in_user(AccountsFixtures.user_fixture())
      |> live(~p"/a/#{asset.public_id}/s")

    assert html =~ "Field Go-Kit"
    assert has_element?(lv, "#sighting-form")
    refute has_element?(lv, "#sightings")
  end

  test "the form asks for no call sign or other identity", %{conn: conn} do
    member = McEmcommFixtures.member_fixture(%{call_sign: "W2PRE"})
    asset = McEmcommFixtures.asset_fixture()

    {:ok, lv, _html} =
      conn
      |> log_in_user(member.user)
      |> live(~p"/a/#{asset.public_id}/s")

    assert has_element?(lv, "#sighting-form textarea[name='sighting[note]']")
    refute has_element?(lv, "#sighting-form [name='sighting[call_sign]']")
  end

  test "redirects for an unknown public_id", %{conn: conn} do
    assert {:error, {:live_redirect, %{to: "/"}}} =
             conn
             |> log_in_user(AccountsFixtures.user_fixture())
             |> live(~p"/a/ZZZZZZ/s")
  end

  test "the full three-update-point flow: connect, geolocation, and submit", %{conn: conn} do
    operation = McEmcommFixtures.operation_fixture()
    member = McEmcommFixtures.member_fixture(%{call_sign: "W2SIT"})
    asset = McEmcommFixtures.asset_fixture()

    {:ok, lv, _html} =
      conn
      |> log_in_user(member.user)
      |> live(~p"/a/#{asset.public_id}/s")

    render_hook(lv, "client_env", %{
      "timezone" => "America/New_York",
      "screen_w" => 390,
      "screen_h" => 844,
      "touch" => true
    })

    render_hook(lv, "geolocation", %{"lat" => 43.1568, "lng" => -77.6090, "accuracy" => 5.0})

    lv
    |> form("#sighting-form", sighting: %{note: "all clear"})
    |> render_submit()

    assert has_element?(lv, "#sighting-submitted")

    [sighting] = Sightings.list_for_asset_admin_view(asset.id)
    assert sighting.timezone == "America/New_York"
    assert sighting.touch == true
    assert %Geo.Point{} = sighting.point
    assert sighting.user_id == member.user_id
    assert sighting.member_id == member.id
    assert sighting.operation_id == operation.id

    assert [attendance] = Operations.list_attendance(operation.id)
    assert attendance.sighting_id == sighting.id
    assert attendance.source == :asset_checkin
  end

  test "a forged call sign does not credit that member", %{conn: conn} do
    operation = McEmcommFixtures.operation_fixture()
    other = McEmcommFixtures.member_fixture(%{call_sign: "W2OTH"})
    user = AccountsFixtures.user_fixture()
    asset = McEmcommFixtures.asset_fixture()

    {:ok, lv, _html} = conn |> log_in_user(user) |> live(~p"/a/#{asset.public_id}/s")

    render_hook(lv, "geolocation", %{"lat" => 43.1568, "lng" => -77.6090, "accuracy" => 5.0})

    lv
    |> form("#sighting-form")
    |> render_submit(%{sighting: %{call_sign: other.call_sign}})

    [sighting] = Sightings.list_for_asset_admin_view(asset.id)
    assert sighting.user_id == user.id
    assert is_nil(sighting.member_id)
    assert is_nil(sighting.call_sign)
    assert Operations.list_attendance(operation.id) == []
  end

  test "geolocation denial is recorded", %{conn: conn} do
    asset = McEmcommFixtures.asset_fixture()

    {:ok, lv, _html} =
      conn
      |> log_in_user(AccountsFixtures.user_fixture())
      |> live(~p"/a/#{asset.public_id}/s")

    render_hook(lv, "geolocation_denied", %{})

    [sighting] = Sightings.list_for_asset_admin_view(asset.id)
    assert sighting.geo_denied == true
  end
end
