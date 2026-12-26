defmodule McEmcomm.MCP.Tools.EditCheckin do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.CheckinLocation
  alias McEmcomm.MCP.Tools.Present
  alias McEmcomm.Net
  alias McEmcomm.OAuth.Scopes
  alias McEmcomm.TacticalCallSign

  @impl true
  def name, do: "edit_checkin"
  @impl true
  def title, do: "Edit a check-in"

  @impl true
  def description,
    do:
      "Corrects a check-in on a net, on the air or ended. Only the fields you send change. " <>
        "A corrected `call_sign` is matched to a member again. `location` is \"qth\" (the " <>
        "matched member's home), \"none\", the name of a catalog location from " <>
        "list_locations, or the name of one of the net's operation locations. A null " <>
        "`notes` or `tactical_call_sign` clears it."

  @impl true
  def input_schema do
    Schemas.object(
      %{
        "net_id" => Schemas.id("Net id."),
        "checkin_id" => Schemas.id("Check-in id from list_net_checkins or add_checkin."),
        "call_sign" => Schemas.string("Corrected station call sign.", min: 1, max: 16),
        "tactical_call_sign" =>
          Schemas.nullable(
            Schemas.string("The tactical call sign, or null to clear it.",
              min: 1,
              max: TacticalCallSign.max_length()
            )
          ),
        "location" =>
          Schemas.string(
            ~s(Either "qth", "none", a catalog location name, or an operation location name.),
            min: 1,
            max: 160
          ),
        "notes" =>
          Schemas.nullable(Schemas.string("Operator notes, or null to clear them.", max: 1000))
      },
      ~w(net_id checkin_id)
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
         {:ok, checkin} <- fetch_checkin(session, args["checkin_id"]),
         {:ok, attrs} <- attrs(args, session),
         {:ok, updated} <- Net.update_checkin(session, checkin, attrs) do
      {:ok, Present.checkin(updated)}
    end
  end

  # Absent keys stay absent, so the context leaves those fields alone.
  defp attrs(args, session) do
    attrs = take_attrs(args, ~w(call_sign tactical_call_sign notes))

    case args do
      %{"location" => name} ->
        with {:ok, ref} <- CheckinLocation.ref(name, session),
             do: {:ok, Map.put(attrs, "location_ref", ref)}

      _keep ->
        {:ok, attrs}
    end
  end
end
