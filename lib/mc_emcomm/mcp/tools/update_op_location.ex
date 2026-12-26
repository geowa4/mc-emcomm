defmodule McEmcomm.MCP.Tools.UpdateOpLocation do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.Present
  alias McEmcomm.OAuth.Scopes
  alias McEmcomm.Operations

  # The columns are 32-bit integers.
  @max_integer 2_147_483_647

  @impl true
  def name, do: "update_op_location"
  @impl true
  def title, do: "Update an operation location"

  @impl true
  def description,
    do:
      "Edits a location of an operation, keeping its id (administrators only). Only the fields sent change. Names are unique within an operation. Sightings and check-ins already recorded are not re-matched or moved."

  @impl true
  def input_schema do
    Schemas.object(
      %{
        "operation_id" => Schemas.id("Operation id."),
        "location_id" => Schemas.id("Location id."),
        "name" => Schemas.string("Location name.", min: 1, max: 160),
        "location" => Schemas.point(),
        "geofence_radius_m" => %{
          "type" => "integer",
          "minimum" => 1,
          "maximum" => @max_integer,
          "description" => "Radius in meters."
        },
        "notes" => Schemas.string("Notes; an empty string clears them.", max: 1000),
        "position" => %{
          "type" => "integer",
          "minimum" => 0,
          "maximum" => @max_integer,
          "description" => "Display order."
        }
      },
      ["operation_id", "location_id"]
    )
  end

  @impl true
  def output_schema, do: Schemas.operation_location()
  @impl true
  def annotations, do: Tool.write(idempotent: true)
  @impl true
  def required_scope, do: Scopes.operations()
  @impl true
  def required_role, do: :admin

  @impl true
  def run(args, _context) do
    attrs = take_attrs(args, ~w(name geofence_radius_m notes position))

    attrs =
      if args["location"], do: Map.put(attrs, "point", to_point(args["location"])), else: attrs

    with {:ok, op} <- fetch(args["operation_id"], &Operations.get_operation/1, "Operation"),
         {:ok, location} <- fetch_location(op, args["location_id"]),
         {:ok, updated} <- Operations.update_operation_location(location, attrs) do
      {:ok, Present.operation_location(updated)}
    end
  end
end
