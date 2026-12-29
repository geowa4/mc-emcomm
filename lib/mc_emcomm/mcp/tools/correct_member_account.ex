defmodule McEmcomm.MCP.Tools.CorrectMemberAccount do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.Present
  alias McEmcomm.Members
  alias McEmcomm.OAuth.Scopes
  alias McEmcommWeb.UserAuth

  @impl true
  def name, do: "correct_member_account"
  @impl true
  def title, do: "Correct a member's email or call sign"

  @impl true
  def description,
    do:
      "Corrects the email address or call sign a member mistyped when signing up " <>
        "(administrators only). Works for a pending, rejected, or inactive member, and for an " <>
        "approved one who never confirmed their address; refused for anyone else. Only the " <>
        "fields sent change. A new email address removes the account's password, logs it out " <>
        "everywhere, and must be confirmed by the member through a login link sent to it, so " <>
        "check the address with the user first. An approved member is emailed how to log in; " <>
        "others hear nothing until they are approved."

  @impl true
  def input_schema do
    Schemas.object(
      %{
        "member_id" => Schemas.id("Member id."),
        "email" => Schemas.string("The correct email address.", min: 3, max: 160),
        "call_sign" =>
          Schemas.string("The correct call sign; an empty string clears it.", max: 16)
      },
      ["member_id"]
    )
  end

  @impl true
  def output_schema, do: Schemas.directory_member()
  @impl true
  def annotations, do: Tool.write(destructive: true)
  @impl true
  def required_scope, do: Scopes.membership()
  @impl true
  def required_role, do: :admin

  @impl true
  def run(args, context) do
    attrs = take_attrs(args, ~w(email call_sign))

    with :ok <- check_given(attrs),
         {:ok, member} <- fetch(args["member_id"], &Members.get_member/1, "Member"),
         {:ok, %{member: corrected, expired_tokens: expired_tokens}} <-
           Members.correct_account(member, attrs, context.scope.user) do
      UserAuth.disconnect_sessions(expired_tokens)
      {:ok, Present.directory_member(%{corrected | positions: member.positions})}
    end
  end

  defp check_given(attrs) when map_size(attrs) == 0,
    do: {:error, "Send the email, the call_sign, or both."}

  defp check_given(_attrs), do: :ok
end
