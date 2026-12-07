defmodule McEmcomm.TacticalCallSign do
  @moduledoc """
  A tactical call sign (§33): the name a station goes by for the length of
  an operation or net, such as "SAG1" or "Rest Stop 2", in place of the
  operator's own call sign. It is free text, kept as typed and compared
  without regard to case.
  """

  import Ecto.Changeset

  @max_length 32
  def max_length, do: @max_length

  @doc "Trims, collapses inner whitespace, and turns a blank into `nil`."
  @spec normalize(term()) :: String.t() | nil
  def normalize(value) when is_binary(value) do
    case value |> String.split() |> Enum.join(" ") do
      "" -> nil
      tactical -> tactical
    end
  end

  def normalize(_value), do: nil

  @doc "Whether two tactical call signs name the same station."
  @spec same?(String.t() | nil, String.t() | nil) :: boolean()
  def same?(a, b) when is_binary(a) and is_binary(b),
    do: String.downcase(a) == String.downcase(b)

  def same?(_a, _b), do: false

  @doc "Normalizes and bounds a cast `field` holding a tactical call sign."
  @spec validate(Ecto.Changeset.t(), atom()) :: Ecto.Changeset.t()
  def validate(changeset, field \\ :tactical_call_sign) do
    changeset
    |> update_change(field, &normalize/1)
    |> validate_length(field, max: @max_length)
  end
end
