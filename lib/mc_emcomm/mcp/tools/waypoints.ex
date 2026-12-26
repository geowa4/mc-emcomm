defmodule McEmcomm.MCP.Tools.Waypoints do
  @moduledoc """
  What the GPX waypoint tools share: finding the attachment and reading its
  waypoints (SPEC.md §31).
  """

  import McEmcomm.MCP.Tools.Support, only: [fetch: 3, fetch_attachment: 2]

  alias McEmcomm.Gpx
  alias McEmcomm.Operations
  alias McEmcomm.Operations.Operation

  @doc "The operation and the waypoints of its GPX attachment, read from storage."
  @spec read(map()) :: {:ok, Operation.t(), [Gpx.waypoint()]} | {:error, String.t()}
  def read(%{"operation_id" => operation_id, "attachment_id" => attachment_id}) do
    with {:ok, op} <- fetch(operation_id, &Operations.get_operation/1, "Operation"),
         {:ok, attachment} <- fetch_attachment(op, attachment_id),
         {:ok, waypoints} <- read_file(attachment) do
      {:ok, op, waypoints}
    end
  end

  defp read_file(attachment) do
    with true <- Operations.gpx_attachment?(attachment),
         {:ok, waypoints} <- Operations.read_waypoints(attachment) do
      {:ok, waypoints}
    else
      {:error, :unavailable} ->
        {:error, "#{attachment.filename} could not be read from storage; try again."}

      _not_gpx ->
        {:error, "#{attachment.filename} is not a GPX file, so it has no waypoints."}
    end
  end
end
