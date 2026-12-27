defmodule McEmcomm.MCP.Tools.Positions do
  @moduledoc """
  What the leadership position tools share. Holding a position with
  `grants_admin` makes a member an administrator, so the connector neither
  sets that flag, changes who holds such a position, nor deletes one
  (SPEC.md §28).
  """

  import McEmcomm.MCP.Tools.Support, only: [fetch: 3]

  alias McEmcomm.Members
  alias McEmcomm.Members.Position

  @doc "The attributes the tools may write; `grants_admin` is left out on purpose."
  def fields, do: ~w(name sort_order notify_on_new_member)

  @doc "The position, unless changing its holder would grant or remove administrator access."
  @spec fetch_for_holder_change(term()) :: {:ok, Position.t()} | {:error, String.t()}
  def fetch_for_holder_change(id),
    do: fetch_ordinary(id, "its holder can only be changed")

  @doc "The position, unless it grants administrator access."
  @spec fetch_for_deletion(term()) :: {:ok, Position.t()} | {:error, String.t()}
  def fetch_for_deletion(id), do: fetch_ordinary(id, "it can only be deleted")

  defp fetch_ordinary(id, restriction) do
    case fetch(id, &Members.get_position/1, "Position") do
      {:ok, %Position{grants_admin: true, name: name}} ->
        {:error,
         "#{name} grants administrator access, so #{restriction} on the " <>
           "website, at /admin/positions."}

      result ->
        result
    end
  end
end
