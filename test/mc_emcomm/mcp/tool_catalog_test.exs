defmodule McEmcomm.MCP.ToolCatalogTest do
  @moduledoc """
  Who may call each MCP tool, and what it promises about itself. A new tool
  fails here until its tier is written down.
  """
  use ExUnit.Case, async: true

  alias McEmcomm.MCP.Tools.Registry

  # {scope, role} => {reads, writes, destructive writes}
  @catalog %{
    {"emcomm:member", :pending} => {~w(get_my_profile), ~w(update_my_profile), []},
    {"emcomm:member", :member} =>
      {~w(list_active_nets list_net_checkins nearest_stations search_members
          list_assets get_asset list_catalog list_locations list_documents list_past_nets
          propose_my_sync), ~w(start_net add_checkin set_net_tactical_call_sign edit_checkin
          rename_net set_net_aprs_keyword set_net_operation),
       ~w(end_net check_out_station assign_net_control vacate_net_control accept_my_sync)},
    {"emcomm:operations", :member} =>
      {~w(list_ops get_op list_op_rsvps list_op_attendance list_op_routes get_op_attachment_url),
       ~w(rsvp_op mark_op_attendance), []},
    {"emcomm:operations", :admin} =>
      {~w(list_op_waypoints),
       ~w(create_op copy_op update_op add_op_location update_op_location set_op_tactical_call_sign
          import_op_waypoints record_op_attendance), ~w(delete_op remove_op_location)},
    {"emcomm:membership", :admin} =>
      {~w(list_pending_members get_member list_positions propose_member_sync),
       ~w(invite_member approve_member create_asset update_asset create_catalog_item
          update_catalog_item create_location update_location create_position
          update_position reorder_positions),
       ~w(transition_member correct_member_account assign_position vacate_position
          delete_position accept_member_sync)}
  }

  test "every tool is in the tier and has the effect written down for it" do
    expected =
      for {tier, {reads, writes, destructive}} <- @catalog,
          {names, effect} <- [{reads, :read}, {writes, :write}, {destructive, :destroy}],
          name <- names,
          into: %{},
          do: {name, {tier, effect}}

    actual =
      Map.new(Registry.all(), fn tool ->
        {tool.name(), {{tool.required_scope(), tool.required_role()}, effect(tool.annotations())}}
      end)

    assert actual == expected
  end

  test "names, titles, and hints are within what clients accept" do
    for tool <- Registry.all() do
      assert tool.name() =~ ~r/^[a-z]+(_[a-z]+)*$/ and String.length(tool.name()) <= 30
      assert tool.title() != "" and tool.description() != ""
      assert tool.annotations()["openWorldHint"] == false
    end
  end

  defp effect(%{"readOnlyHint" => true, "destructiveHint" => false}), do: :read
  defp effect(%{"readOnlyHint" => false, "destructiveHint" => true}), do: :destroy
  defp effect(%{"readOnlyHint" => false, "destructiveHint" => false}), do: :write
end
