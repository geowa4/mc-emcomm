defmodule McEmcomm.MCP.Tools.CopyOp do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.Present
  alias McEmcomm.OAuth.Scopes
  alias McEmcomm.Operations

  @impl true
  def name, do: "copy_op"
  @impl true
  def title, do: "Copy an operation"

  @impl true
  def description,
    do:
      "Creates a new operation from an existing one (administrators only), with copies of " <>
        "its locations, attachments, and routes. The new operation needs its own start and " <>
        "end; title, description, and visibility are the source's unless given. Tactical call " <>
        "signs, RSVPs, and attendance are not copied. Returns the new operation."

  @impl true
  def input_schema do
    Schemas.object(
      %{
        "operation_id" => Schemas.id("Id of the operation to copy."),
        "starts_at" => Schemas.datetime("Start of the copy, ISO 8601 with offset."),
        "ends_at" => Schemas.datetime("End of the copy, ISO 8601 with offset; after starts_at."),
        "title" => Schemas.string("Title (default: the source's).", min: 1, max: 200),
        "description" =>
          Schemas.string("Description (default: the source's; empty for none).", max: 5000),
        "visibility" =>
          Schemas.string("Visibility (default: the source's).", enum: ~w(public members))
      },
      ["operation_id", "starts_at", "ends_at"]
    )
  end

  @impl true
  def output_schema, do: Schemas.operation()
  @impl true
  def annotations, do: Tool.write()
  @impl true
  def required_scope, do: Scopes.operations()
  @impl true
  def required_role, do: :admin

  @impl true
  def run(args, context) do
    user_id = context.scope.user.id

    with {:ok, source} <- fetch(args["operation_id"], &Operations.get_operation/1, "Operation"),
         {:ok, starts_at} <- parse_datetime(args["starts_at"], "starts_at"),
         {:ok, ends_at} <- parse_datetime(args["ends_at"], "ends_at"),
         {:ok, copy} <-
           Operations.copy_operation(
             source,
             attrs(source, args, starts_at, ends_at, user_id),
             user_id
           ) do
      {:ok, Present.operation(Operations.get_operation!(copy.id))}
    end
  end

  # As the web's copy form is prefilled: never the source's window.
  defp attrs(source, args, starts_at, ends_at, user_id) do
    %{
      "title" => source.title,
      "description" => source.description,
      "visibility" => source.visibility
    }
    |> Map.merge(take_attrs(args, ~w(title description visibility)))
    |> Map.merge(%{"starts_at" => starts_at, "ends_at" => ends_at, "created_by_id" => user_id})
  end
end
