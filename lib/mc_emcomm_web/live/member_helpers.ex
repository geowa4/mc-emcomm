defmodule McEmcommWeb.MemberHelpers do
  @moduledoc "How pages name a member in one line, and offer members in a select."

  alias McEmcomm.Members.Member

  @doc "The member's name, with the call sign in parentheses when they have one."
  @spec label(Member.t()) :: String.t()
  def label(%Member{call_sign: call_sign, name: name}) when call_sign not in [nil, ""],
    do: "#{name} (#{call_sign})"

  def label(%Member{name: name}), do: name

  @doc "Members as `{label, id}` select options, in the order given."
  @spec options([Member.t()]) :: [{String.t(), integer()}]
  def options(members), do: Enum.map(members, &{label(&1), &1.id})
end
