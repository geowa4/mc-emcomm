defmodule McEmcomm.MCP.Tools.CheckinLocation do
  @moduledoc """
  Turns the `location` argument of the check-in tools into the reference
  `McEmcomm.Net` resolves: `"qth"`, `"none"`, or the catalog or operation
  location the caller named.
  """

  alias McEmcomm.Locations
  alias McEmcomm.Net.NetSession

  @spec ref(String.t(), NetSession.t()) :: {:ok, String.t()} | {:error, String.t()}
  def ref(name, _session) when name in ["qth", "none"], do: {:ok, name}

  def ref(name, %NetSession{} = session) do
    wanted = String.downcase(String.trim(name))
    catalog = Locations.list_default_locations()
    operation_locations = if session.operation, do: session.operation.locations, else: []

    cond do
      match = Enum.find(catalog, &(String.downcase(&1.name) == wanted)) ->
        {:ok, "default:#{match.id}"}

      match = Enum.find(operation_locations, &(String.downcase(&1.name) == wanted)) ->
        {:ok, "op:#{match.id}"}

      true ->
        names = Enum.map(catalog, & &1.name) ++ Enum.map(operation_locations, & &1.name)

        {:error,
         ~s(Unknown location #{inspect(name)}. Use "qth", "none", or one of: ) <>
           Enum.map_join(names, ", ", &inspect/1) <> "."}
    end
  end
end
