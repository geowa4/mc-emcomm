defmodule McEmcommWeb.AppLive.FrequenciesTest do
  use McEmcommWeb.ConnCase, async: true

  import McEmcomm.McEmcommFixtures
  import Phoenix.LiveViewTest

  setup %{conn: conn} do
    vhf = frequency_fixture(%{channel_name: "Primary VHF", remarks: "Cobbs Hill"})

    mesh =
      frequency_fixture(%{band: :"33cm", channel_name: "Mesh", rx_frequency: "906.875", mode: :D})

    %{conn: log_in_user(conn, member_fixture().user), vhf: vhf, mesh: mesh}
  end

  test "only approved members and administrators see the list", %{conn: conn} do
    assert {:error, {:redirect, %{to: "/users/log-in"}}} =
             live(build_conn(), ~p"/app/frequencies")

    pending = log_in_user(build_conn(), pending_member_fixture().user)
    assert {:error, {:redirect, %{to: "/"}}} = live(pending, ~p"/app/frequencies")

    {:ok, lv, _html} = live(conn, ~p"/app/frequencies")
    refute has_element?(lv, "#manage-frequencies")

    admin = log_in_user(build_conn(), admin_scope_fixture().user)
    {:ok, lv, _html} = live(admin, ~p"/app/frequencies")
    assert has_element?(lv, "#manage-frequencies")
  end

  test "all bands are ticked at first, and the form carries every frequency", ctx do
    {:ok, lv, _html} = live(ctx.conn, ~p"/app/frequencies")

    refute has_element?(lv, "#frequency-bands input[type=checkbox]:not([checked])")
    assert has_element?(lv, "#frequency-#{ctx.vhf.id}", "146.9400 W")
    assert has_element?(lv, "#frequency-#{ctx.mesh.id}", "906.8750")
    assert has_element?(lv, "#ics-217 td", "Primary VHF")
    assert has_element?(lv, "#ics-217 td", "Cobbs Hill")
    assert has_element?(lv, "#ics-217 td", "Mesh")
    assert has_element?(lv, "#ics-217 .ics-heading td", "All")
  end

  test "the form holds exactly the bands shown, and the address keeps them", ctx do
    {:ok, lv, _html} = live(ctx.conn, ~p"/app/frequencies")

    lv |> element("#frequency-bands") |> render_change(%{"bands" => ["", "33cm", "bogus"]})
    assert_patch(lv, ~p"/app/frequencies?bands=33cm")

    refute has_element?(lv, "#frequency-#{ctx.vhf.id}")
    refute has_element?(lv, "#ics-217 td", "Primary VHF")
    assert has_element?(lv, "#ics-217 td", "Mesh")
    assert has_element?(lv, "#ics-217 .ics-heading td", "33 cm (902-928 MHz)")

    {:ok, lv, _html} = live(ctx.conn, ~p"/app/frequencies?bands=2m,bogus")
    assert has_element?(lv, "#frequency-#{ctx.vhf.id}")
    refute has_element?(lv, "#frequency-#{ctx.mesh.id}")
  end

  test "select none and select all", ctx do
    {:ok, lv, _html} = live(ctx.conn, ~p"/app/frequencies")

    lv |> element("#frequency-bands-none") |> render_click()
    assert_patch(lv, ~p"/app/frequencies?bands=none")
    refute has_element?(lv, "#frequency-bands input[checked]")
    refute has_element?(lv, "#frequency-#{ctx.vhf.id}")
    assert has_element?(lv, "#print-217[disabled]")

    lv |> element("#frequency-bands-all") |> render_click()
    assert_patch(lv, ~p"/app/frequencies")
    assert has_element?(lv, "#frequency-#{ctx.vhf.id}")
    assert has_element?(lv, "#print-217:not([disabled])")
  end

  test "a long list is split into numbered sheets", ctx do
    for _ <- 1..14, do: frequency_fixture()
    {:ok, lv, _html} = live(ctx.conn, ~p"/app/frequencies")

    assert has_element?(lv, "#ics-217 .ics-sheet:nth-child(2) .ics-footer", "Page 2 of 2")
    refute has_element?(lv, "#ics-217 .ics-sheet:nth-child(3)")
  end
end
