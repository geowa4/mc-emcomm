defmodule McEmcomm.MCP.Tools.SetNetTacticalCallSign do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.Present
  alias McEmcomm.Net
  alias McEmcomm.OAuth.Scopes
  alias McEmcomm.TacticalCallSign

  @impl true
  def name, do: "set_net_tactical_call_sign"
  @impl true
  def title, do: "Set a station's tactical call sign"

  @impl true
  def description,
    do:
      "Gives a station that is on a net a tactical call sign (such as SAG1), the name it " <>
        "goes by for the rest of the net, or clears it with null. Name the station by its " <>
        "own call sign. A tactical call sign belongs to one station on the air at a time."

  @impl true
  def input_schema do
    Schemas.object(
      %{
        "net_id" => Schemas.id("Net id from list_active_nets or start_net."),
        "call_sign" => Schemas.string("The station's own call sign.", min: 1, max: 16),
        "tactical_call_sign" =>
          Schemas.nullable(
            Schemas.string("The tactical call sign, or null to clear it.",
              min: 1,
              max: TacticalCallSign.max_length()
            )
          )
      },
      ~w(net_id call_sign tactical_call_sign)
    )
  end

  @impl true
  def output_schema, do: Schemas.checkin()
  @impl true
  def annotations, do: Tool.write(idempotent: true)
  @impl true
  def required_scope, do: Scopes.member()
  @impl true
  def required_role, do: :member

  @impl true
  def run(args, context) do
    with {:ok, _member} <- approved_member(context),
         {:ok, session} <- fetch(args["net_id"], &Net.get_session/1, "Net"),
         :ok <- on_air(session),
         {:ok, checkin} <-
           Net.set_tactical_call_sign(session, args["call_sign"], args["tactical_call_sign"]) do
      {:ok, Present.checkin(checkin)}
    end
  end

  defp on_air(%{ended_at: nil}), do: :ok

  defp on_air(session),
    do: {:error, "Net #{session.id} has ended, so no station on it can be renamed."}
end
