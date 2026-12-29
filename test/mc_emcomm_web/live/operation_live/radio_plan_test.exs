defmodule McEmcommWeb.OperationLive.RadioPlanTest do
  use McEmcommWeb.ConnCase, async: true

  import McEmcomm.McEmcommFixtures
  import Phoenix.LiveViewTest

  alias McEmcomm.Operations

  setup %{conn: conn} do
    operation = operation_fixture(%{"title" => "Marathon", "visibility" => "public"})
    %{conn: log_in_user(conn, member_fixture().user), operation: operation}
  end

  defp plan(operation) do
    {:ok, 1} =
      Operations.add_radio_plan_channels(operation, [
        frequency_fixture(%{channel_name: "Secret Net"}).id
      ])

    {:ok, _} =
      Operations.save_radio_plan(operation, %{
        "period_from" => ~U[2027-05-01 07:30:00Z],
        "period_to" => ~U[2027-05-01 18:00:00Z],
        "prepared_by" => "Pat Preparer",
        "special_instructions" => "Use tone"
      })
  end

  test "visitors and pending members are turned away", %{operation: operation} do
    path = ~p"/app/operations/#{operation.id}/ics-205"
    assert {:error, {:redirect, %{to: "/users/log-in"}}} = live(build_conn(), path)
    pending = log_in_user(build_conn(), pending_member_fixture().user)
    assert {:error, {:redirect, %{to: "/"}}} = live(pending, path)
  end

  test "a member reads the form, reached from the operation once there is a plan", ctx do
    path = ~p"/app/operations/#{ctx.operation.id}/ics-205"
    {:ok, lv, _html} = live(ctx.conn, ~p"/app/operations/#{ctx.operation.id}")
    refute has_element?(lv, "#radio-plan-link")
    {:ok, lv, _html} = live(ctx.conn, path)
    assert has_element?(lv, "#radio-plan-empty")
    refute has_element?(lv, "#print-205")

    plan(ctx.operation)

    {:ok, lv, _html} = live(ctx.conn, ~p"/app/operations/#{ctx.operation.id}")
    assert has_element?(lv, "#radio-plan-link")

    {:ok, lv, _html} = live(ctx.conn, path)
    assert has_element?(lv, "#print-205")
    refute has_element?(lv, "#edit-radio-plan")
    assert has_element?(lv, "#ics-205 .ics-205-top", "Marathon")
    assert has_element?(lv, "#ics-205 .ics-205-period", "05/01/2027")
    assert has_element?(lv, "#ics-205 .ics-205-period", "07:30")
    assert has_element?(lv, "#ics-205 td", "Secret Net")
    assert has_element?(lv, "#ics-205 td", "146.9400 W")
    assert has_element?(lv, "#ics-205 .ics-205-instructions", "Use tone")
    assert has_element?(lv, "#ics-205 .ics-205-prepared", "Pat Preparer")
  end

  test "an administrator can go and edit it", %{operation: operation} do
    admin = log_in_user(build_conn(), admin_scope_fixture().user)
    {:ok, lv, _html} = live(admin, ~p"/app/operations/#{operation.id}/ics-205")
    assert has_element?(lv, "#edit-radio-plan")
    {:ok, lv, _html} = live(admin, ~p"/admin/operations/#{operation.id}/edit")
    assert has_element?(lv, "#radio-plan-link")
  end

  test "the public page of the operation shows nothing of the plan", %{operation: operation} do
    plan(operation)
    {:ok, _lv, html} = live(build_conn(), ~p"/operations/#{operation.id}")
    assert html =~ "Marathon"
    refute html =~ "Secret Net"
    refute html =~ "ICS 205"
    refute html =~ "Use tone"
  end
end
