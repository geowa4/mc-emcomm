defmodule McEmcommWeb.AdminLive.RadioPlanTest do
  use McEmcommWeb.ConnCase, async: true

  import McEmcomm.McEmcommFixtures
  import Phoenix.LiveViewTest

  alias McEmcomm.Frequencies
  alias McEmcomm.Operations

  setup %{conn: conn} do
    operation = operation_fixture()

    %{
      conn: log_in_user(conn, admin_scope_fixture().user),
      operation: operation,
      path: ~p"/admin/operations/#{operation.id}/ics-205",
      vhf: frequency_fixture(%{channel_name: "VHF", remarks: "From the 217"}),
      uhf: frequency_fixture(%{band: :"70cm", channel_name: "UHF", rx_frequency: "444.1"})
    }
  end

  defp channels(operation), do: Operations.get_radio_plan(operation.id).channels

  defp tick(lv, ids),
    do: lv |> element("#radio-plan-picker") |> render_change(%{"frequencies" => ["" | ids]})

  defp add(lv), do: lv |> element("#radio-plan-picker") |> render_submit()

  test "members and visitors are turned away", %{path: path} do
    assert {:error, {:redirect, %{to: "/users/log-in"}}} = live(build_conn(), path)
    member = log_in_user(build_conn(), member_fixture().user)
    assert {:error, {:redirect, %{to: "/"}}} = live(member, path)
  end

  test "opening the page saves nothing and starts from the operation", ctx do
    conn = put_connect_params(ctx.conn, %{"tz_offset_minutes" => -300})
    {:ok, lv, _html} = live(conn, ctx.path)

    starts = Calendar.strftime(ctx.operation.starts_at, "%Y-%m-%dT%H:%M")

    assert has_element?(lv, "#radio_plan_period_from[value^='#{starts}']")
    assert has_element?(lv, "#radio_plan_prepared_at[value]")
    assert has_element?(lv, "#radio-plan-channels-empty")
    refute has_element?(lv, "#view-radio-plan")
    assert Operations.get_radio_plan(ctx.operation.id) == nil
  end

  test "an administrator with a profile is the preparer", ctx do
    member = member_fixture()
    position = position_fixture(%{grants_admin: true})
    {:ok, _} = McEmcomm.Members.update_member_positions(member, [position.id])

    {:ok, lv, _html} = live(log_in_user(build_conn(), member.user), ctx.path)
    assert has_element?(lv, "#radio_plan_prepared_by[value*='#{member.name}']")
  end

  test "saves the details and refuses a period that ends before it starts", ctx do
    {:ok, lv, _html} = live(ctx.conn, ctx.path)
    bad = %{period_from: "2027-01-02T08:00", period_to: "2027-01-01T08:00"}

    assert lv |> form("#radio-plan-form", radio_plan: bad) |> render_change() =~ "must be after"
    assert lv |> form("#radio-plan-form", radio_plan: bad) |> render_submit() =~ "must be after"

    good = %{bad | period_to: "2027-01-02T20:00"} |> Map.put(:special_instructions, "Use PL")
    assert lv |> form("#radio-plan-form", radio_plan: good) |> render_submit() =~ "saved"
    assert Operations.get_radio_plan(ctx.operation.id).special_instructions == "Use PL"
    assert has_element?(lv, "#view-radio-plan")
  end

  test "a selection survives a change of bands, and unsaved details survive adding", ctx do
    {:ok, lv, _html} = live(ctx.conn, ctx.path)

    lv
    |> form("#radio-plan-form", radio_plan: %{special_instructions: "Typed"})
    |> render_change()

    tick(lv, [ctx.vhf.id])
    lv |> element("#picker-bands") |> render_change(%{"bands" => ["70cm"]})
    refute has_element?(lv, "#pick-#{ctx.vhf.id}")
    tick(lv, [ctx.uhf.id])
    assert has_element?(lv, "#add-channels", "Add 2 selected")
    add(lv)

    assert Enum.map(channels(ctx.operation), & &1.channel_name) == ~w(VHF UHF)
    assert has_element?(lv, "#radio_plan_special_instructions", "Typed")
    assert has_element?(lv, "#pick-#{ctx.uhf.id}[disabled]")
  end

  test "select all shown, clear, and the band buttons", ctx do
    {:ok, lv, _html} = live(ctx.conn, ctx.path)

    lv |> element("#picker-select-all") |> render_click()
    assert has_element?(lv, "#add-channels", "Add 2 selected")
    lv |> element("#picker-select-none") |> render_click()
    assert has_element?(lv, "#add-channels[disabled]")

    lv |> element("#picker-bands-none") |> render_click()
    assert has_element?(lv, "#picker-empty")
    lv |> element("#picker-bands-all") |> render_click()
    assert has_element?(lv, "#pick-#{ctx.vhf.id}")
  end

  test "remarks start from the frequency and are edited without changing it", ctx do
    {:ok, 1} = Operations.add_radio_plan_channels(ctx.operation, [ctx.vhf.id])
    [channel] = channels(ctx.operation)
    {:ok, lv, _html} = live(ctx.conn, ctx.path)
    form = "#radio-plan-channel-form-#{channel.id}"
    assert has_element?(lv, "#{form} input[value='From the 217']")

    lv
    |> form(form, channel: %{function: "Command", remarks: "For this event"})
    |> render_change()

    assert has_element?(lv, "#radio-plan-status", "VHF saved.")
    assert [%{function: "Command", remarks: "For this event"}] = channels(ctx.operation)
    assert Frequencies.get_frequency(ctx.vhf.id).remarks == "From the 217"

    lv |> form(form, channel: %{function: String.duplicate("a", 101)}) |> render_change()
    assert has_element?(lv, "#radio-plan-status", "VHF was not saved.")
    assert has_element?(lv, "#{form} input[aria-invalid=true]")
  end

  test "moves and removes channels", ctx do
    {:ok, 2} = Operations.add_radio_plan_channels(ctx.operation, [ctx.vhf.id, ctx.uhf.id])
    [vhf, uhf] = channels(ctx.operation)
    {:ok, lv, _html} = live(ctx.conn, ctx.path)

    assert has_element?(lv, "#move-channel-up-#{vhf.id}[disabled]")
    lv |> element("#move-channel-down-#{vhf.id}") |> render_click()
    assert Enum.map(channels(ctx.operation), & &1.id) == [uhf.id, vhf.id]
    lv |> element("#move-channel-up-#{vhf.id}") |> render_click()
    assert Enum.map(channels(ctx.operation), & &1.id) == [vhf.id, uhf.id]

    lv |> element("#remove-channel-#{vhf.id}") |> render_click()
    assert Enum.map(channels(ctx.operation), & &1.id) == [uhf.id]

    assert render_click(lv, "remove_channel", %{"id" => "#{vhf.id}"}) =~
             "no longer on the plan"
  end
end
