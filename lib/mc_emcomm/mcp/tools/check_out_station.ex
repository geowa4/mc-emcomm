defmodule McEmcomm.MCP.Tools.CheckOutStation do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.Present
  alias McEmcomm.Net
  alias McEmcomm.OAuth.Scopes

  @impl true
  def name, do: "check_out_station"
  @impl true
  def title, do: "Check a station out of a net"

  @impl true
  def description,
    do:
      "Logs a station leaving a net, ending one open check-in; the net itself stays on the " <>
        "air. If the station is net control's, the net control role becomes vacant. A " <>
        "check-in that has already ended is returned unchanged. To bring the station back, " <>
        "use add_checkin."

  @impl true
  def input_schema do
    Schemas.object(
      %{
        "net_id" => Schemas.id("Net id."),
        "checkin_id" => Schemas.id("Check-in id from list_net_checkins or add_checkin.")
      },
      ~w(net_id checkin_id)
    )
  end

  @impl true
  def output_schema, do: Schemas.checkin()
  @impl true
  def annotations, do: Tool.write(destructive: true, idempotent: true)
  @impl true
  def required_scope, do: Scopes.member()
  @impl true
  def required_role, do: :member

  @impl true
  def run(args, context) do
    with {:ok, _member} <- approved_member(context),
         {:ok, session} <- fetch(args["net_id"], &Net.get_session/1, "Net"),
         {:ok, checkin} <- fetch_checkin(session, args["checkin_id"]),
         {:ok, ended} <- Net.check_out(checkin) do
      {:ok, Present.checkin(ended)}
    end
  end
end
