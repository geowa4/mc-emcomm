defmodule McEmcomm.MCP.Tools.GetOpAttachmentUrl do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.Present
  alias McEmcomm.OAuth.Scopes
  alias McEmcomm.Operations
  alias McEmcomm.Storage

  @impl true
  def name, do: "get_op_attachment_url"
  @impl true
  def title, do: "Get an operation attachment download link"

  @impl true
  def description,
    do:
      "Returns a short-lived download link for one of an operation's attachments (a plan, " <>
        "a map, a GPX route file), the same link the website's Download button uses. The " <>
        "link works for anyone who has it until it expires, so fetch the file promptly and " <>
        "do not share the link. Attachment ids come from get_op or list_op_routes."

  @impl true
  def input_schema do
    Schemas.object(
      %{
        "operation_id" => Schemas.id("Operation id."),
        "attachment_id" => Schemas.id("Attachment id.")
      },
      ["operation_id", "attachment_id"]
    )
  end

  @impl true
  def output_schema do
    Schemas.object(
      %{
        "attachment" => Schemas.operation_attachment(),
        "url" => Schemas.string("Signed download URL."),
        "expires_in_seconds" => %{
          "type" => "integer",
          "minimum" => 1,
          "description" => "How long the URL stays valid, counted from this call."
        }
      },
      ~w(attachment url expires_in_seconds)
    )
  end

  @impl true
  def annotations, do: Tool.read_only()
  @impl true
  def required_scope, do: Scopes.operations()
  @impl true
  def required_role, do: :member

  @impl true
  def run(args, _context) do
    with {:ok, op} <- fetch(args["operation_id"], &Operations.get_operation/1, "Operation"),
         {:ok, attachment} <- find_attachment(op, args["attachment_id"]) do
      {:ok,
       %{
         "attachment" => Present.operation_attachment(attachment),
         "url" => Storage.presign_download_url(attachment.key),
         "expires_in_seconds" => Storage.download_url_ttl_seconds()
       }}
    end
  end

  defp find_attachment(op, id) do
    case Enum.find(op.attachments, &(&1.id == id)) do
      nil -> {:error, "Operation #{op.id} has no attachment #{id}."}
      attachment -> {:ok, attachment}
    end
  end
end
