defmodule McEmcomm.MCP.Tools.CreatePosition do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.Positions
  alias McEmcomm.MCP.Tools.Present
  alias McEmcomm.Members
  alias McEmcomm.OAuth.Scopes

  @impl true
  def name, do: "create_position"
  @impl true
  def title, do: "Create a leadership position"

  @impl true
  def description,
    do:
      "Adds a vacant leadership position (administrators only). It appears on the public " <>
        "About page at once. A position that grants administrator access can only be " <>
        "created on the website."

  @impl true
  def input_schema do
    Schemas.object(
      %{
        "name" => Schemas.string("Name, unique among positions.", min: 1, max: 160),
        "sort_order" => Schemas.sort_order("Display order, unique; last when left out."),
        "notify_on_new_member" =>
          Schemas.boolean("Email the holder when a new member registers (default false).")
      },
      ["name"]
    )
  end

  @impl true
  def output_schema, do: Schemas.leadership_position()
  @impl true
  def annotations, do: Tool.write()
  @impl true
  def required_scope, do: Scopes.membership()
  @impl true
  def required_role, do: :admin

  @impl true
  def run(args, _context) do
    attrs =
      args
      |> take_attrs(Positions.fields())
      |> Map.put_new_lazy("sort_order", &Members.next_position_sort_order/0)

    with {:ok, position} <- Members.create_position(attrs) do
      {:ok, Present.leadership_position(Members.get_position(position.id))}
    end
  end
end
