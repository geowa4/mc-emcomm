defmodule McEmcommWeb.InventoryLive.ShowTest do
  use McEmcommWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias McEmcomm.AccountsFixtures
  alias McEmcomm.McEmcommFixtures
  alias McEmcomm.Sightings

  setup do
    asset = McEmcommFixtures.asset_fixture(%{name: "Field Go-Kit"})

    submitter = McEmcommFixtures.member_fixture(%{call_sign: "W2SEE"})

    {:ok, sighting} =
      Sightings.record_visit(submitter.user, %{
        asset_id: asset.id,
        session_token: "tok",
        visited_at: DateTime.utc_now(),
        remote_ip: "203.0.113.5",
        user_agent: "SecretAgent/1.0"
      })

    {:ok, _sighting} =
      Sightings.submit(sighting, %{"note" => "spotted"}, current_member: submitter)

    %{asset: asset, submitter: submitter}
  end

  test "a member sees the submission log but no map and no admin-only columns", %{
    conn: conn,
    asset: asset,
    submitter: submitter
  } do
    member = McEmcommFixtures.member_fixture()

    {:ok, _lv, html} =
      conn |> log_in_user(member.user) |> live(~p"/app/inventory/#{asset.public_id}")

    assert html =~ "Recent activity"
    assert html =~ "W2SEE"
    assert html =~ submitter.user.email
    refute html =~ "Sighting map"
    refute html =~ "203.0.113.5"
    refute html =~ "SecretAgent"
  end

  for status <- [:pending, :rejected, :inactive] do
    test "a member sees no email or call sign for a #{status} submitter", %{
      conn: conn,
      asset: asset,
      submitter: submitter
    } do
      submitter
      |> Ecto.Changeset.change(status: unquote(status))
      |> McEmcomm.Repo.update!()

      [sighting] = Sightings.list_for_asset_admin_view(asset.id)

      {:ok, _} =
        Sightings.record_geolocation(sighting, %{
          "point" => %Geo.Point{coordinates: {-77.6090, 43.1568}, srid: 4326}
        })

      member = McEmcommFixtures.member_fixture()

      {:ok, lv, _html} =
        conn |> log_in_user(member.user) |> live(~p"/app/inventory/#{asset.public_id}")

      assert has_element?(lv, "#sightings td", "spotted")
      refute has_element?(lv, "#sightings td", "W2SEE")
      refute has_element?(lv, "#sightings td", submitter.user.email)

      scope = McEmcommFixtures.admin_scope_fixture()

      {:ok, admin_lv, _html} =
        build_conn() |> log_in_user(scope.user) |> live(~p"/app/inventory/#{asset.public_id}")

      assert has_element?(admin_lv, "#sightings td", "W2SEE")
      assert has_element?(admin_lv, "#sightings td", submitter.user.email)
      assert has_element?(admin_lv, "#asset-map[data-markers*='#{submitter.user.email}']")
    end
  end

  test "an admin sees the full sighting log, map, and admin-only columns", %{
    conn: conn,
    asset: asset,
    submitter: submitter
  } do
    scope = McEmcommFixtures.admin_scope_fixture()

    {:ok, lv, html} =
      conn |> log_in_user(scope.user) |> live(~p"/app/inventory/#{asset.public_id}")

    assert html =~ "Sighting log"
    assert html =~ "Sighting map"
    assert html =~ "W2SEE"
    assert html =~ "203.0.113.5"
    # Who was logged in for the scan.
    assert html =~ submitter.user.email
    # Each field is labelled for the stacked layout on narrow screens.
    assert has_element?(lv, "#sightings td[data-label='Seen by']", "203.0.113.5")
  end

  test "the map filter defaults to the last seen date and supports last-N modes", %{
    conn: conn,
    asset: asset
  } do
    last_seen = DateTime.add(DateTime.utc_now(), -5, :day)

    {:ok, located} =
      Sightings.record_visit(AccountsFixtures.user_fixture(), %{
        asset_id: asset.id,
        session_token: "tok-geo",
        visited_at: last_seen
      })

    {:ok, _located} =
      Sightings.record_geolocation(located, %{
        "point" => %Geo.Point{coordinates: {-77.6090, 43.1568}, srid: 4326}
      })

    scope = McEmcommFixtures.admin_scope_fixture()

    {:ok, lv, _html} =
      conn |> log_in_user(scope.user) |> live(~p"/app/inventory/#{asset.public_id}")

    # Defaults to since-mode, prefilled with the last located sighting's date.
    assert has_element?(lv, "#map-filter-since[value='#{DateTime.to_date(last_seen)}']")

    # Switching to a last-N mode hides the date input.
    lv |> element("#map-filter") |> render_change(%{"mode" => "5"})
    refute has_element?(lv, "#map-filter-since")

    # Switching back to since-mode restores the date input with a chosen date.
    lv |> element("#map-filter") |> render_change(%{"mode" => "since", "since" => "2026-08-01"})
    assert has_element?(lv, "#map-filter-since[value='2026-08-01']")
  end

  test "a member never sees the map filter", %{conn: conn, asset: asset} do
    member = McEmcommFixtures.member_fixture()

    {:ok, lv, _html} =
      conn |> log_in_user(member.user) |> live(~p"/app/inventory/#{asset.public_id}")

    refute has_element?(lv, "#map-filter")
  end

  test "redirects for an unknown public_id", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()

    assert {:error, {:live_redirect, %{to: "/app/inventory"}}} =
             conn |> log_in_user(member.user) |> live(~p"/app/inventory/ZZZZZZ")
  end
end
