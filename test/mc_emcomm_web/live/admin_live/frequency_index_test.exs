defmodule McEmcommWeb.AdminLive.FrequencyIndexTest do
  use McEmcommWeb.ConnCase, async: true

  import McEmcomm.McEmcommFixtures
  import Phoenix.LiveViewTest

  alias McEmcomm.Frequencies

  setup %{conn: conn} do
    %{conn: log_in_user(conn, admin_scope_fixture().user)}
  end

  test "members and visitors are turned away" do
    assert {:error, {:redirect, %{to: "/users/log-in"}}} =
             live(build_conn(), ~p"/admin/frequencies")

    member = log_in_user(build_conn(), member_fixture().user)
    assert {:error, {:redirect, %{to: "/"}}} = live(member, ~p"/admin/frequencies")
  end

  test "creates a frequency, reporting mistakes first", %{conn: conn} do
    {:ok, lv, _html} = live(conn, ~p"/admin/frequencies")
    assert has_element?(lv, "#frequencies-empty")
    lv |> element("#new-frequency") |> render_click()

    params = %{band: "33cm", channel_name: "Mesh", rx_frequency: "146.52", mode: "D"}

    assert lv |> form("#frequency-form", frequency: params) |> render_change() =~
             "must be from 902 to 928 MHz"

    assert lv |> form("#frequency-form", frequency: params) |> render_submit() =~
             "must be from 902 to 928 MHz"

    html =
      lv
      |> form("#frequency-form", frequency: %{params | rx_frequency: "906.875"})
      |> render_submit()

    assert html =~ "Mesh saved."
    refute has_element?(lv, "#frequency-form")
    assert [%{band: :"33cm", mode: :D} = mesh] = Frequencies.list_frequencies()
    assert has_element?(lv, "#frequency-#{mesh.id}", "906.8750")
  end

  test "edits remarks and cancels", %{conn: conn} do
    frequency = frequency_fixture()
    {:ok, lv, _html} = live(conn, ~p"/admin/frequencies")

    lv |> element("#frequency-#{frequency.id} button", "Edit") |> render_click()
    lv |> form("#frequency-form", frequency: %{remarks: "Net control"}) |> render_submit()
    assert Frequencies.get_frequency(frequency.id).remarks == "Net control"

    lv |> element("#frequency-#{frequency.id} button", "Edit") |> render_click()
    lv |> element("button", "Cancel") |> render_click()
    refute has_element?(lv, "#frequency-form")
  end

  test "deletes, and copes with one that is already gone", %{conn: conn} do
    [first, second] = [frequency_fixture(), frequency_fixture()]
    {:ok, lv, _html} = live(conn, ~p"/admin/frequencies")

    lv |> element("#frequency-#{first.id} button", "Edit") |> render_click()
    lv |> element("#frequency-#{first.id} button", "Delete") |> render_click()
    assert Frequencies.get_frequency(first.id) == nil
    refute has_element?(lv, "#frequency-form")

    {:ok, _} = Frequencies.delete_frequency(second)

    assert lv |> element("#frequency-#{second.id} button", "Edit") |> render_click() =~
             "no longer in the list"

    refute has_element?(lv, "#frequency-#{second.id}")
    assert render_click(lv, "delete", %{"id" => "nope"}) =~ "no longer in the list"
  end
end
