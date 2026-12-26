defmodule McEmcomm.MCP.Tools.SetNetAprsKeyword do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.Present
  alias McEmcomm.Net
  alias McEmcomm.OAuth.Scopes

  @impl true
  def name, do: "set_net_aprs_keyword"
  @impl true
  def title, do: "Change a net's APRS keyword"

  @impl true
  def description,
    do:
      "Changes the word stations beacon in an APRS comment to check in to a net on the " <>
        "air. It must be a single word, unique among nets on the air (ignoring case). " <>
        "An ended net's keyword cannot be changed."

  @impl true
  def input_schema do
    Schemas.object(
      %{
        "net_id" => Schemas.id("Net id from list_active_nets or start_net."),
        "aprs_keyword" =>
          Schemas.string("The new keyword (2–32 chars, no spaces).", min: 2, max: 32)
      },
      ~w(net_id aprs_keyword)
    )
  end

  @impl true
  def output_schema, do: Schemas.net()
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
         {:ok, updated} <- Net.update_aprs_keyword(session, args["aprs_keyword"]) do
      {:ok, Present.net(updated)}
    end
  end
end
