defmodule McEmcomm.Frequencies.Band do
  @moduledoc """
  The bands a frequency can be listed under (§35), in the order they are shown.

  This list is the only place a band is defined: the schema, the admin form,
  the filters, and the range check all read it. To add one, add a line. A key
  is stored with each frequency and appears in URLs, so never change or remove
  one that is in use.
  """

  # {key, label, {lowest, highest} in MHz}. The amateur bands are the outer
  # edges allowed in the United States. A nil range is not checked.
  @bands [
    {:"160m", "160 m", {"1.8", "2"}},
    {:"80m", "80 m", {"3.5", "4"}},
    {:"60m", "60 m", {"5.33", "5.4065"}},
    {:"40m", "40 m", {"7", "7.3"}},
    {:"30m", "30 m", {"10.1", "10.15"}},
    {:"20m", "20 m", {"14", "14.35"}},
    {:"17m", "17 m", {"18.068", "18.168"}},
    {:"15m", "15 m", {"21", "21.45"}},
    {:"12m", "12 m", {"24.89", "24.99"}},
    {:"10m", "10 m", {"28", "29.7"}},
    {:"6m", "6 m", {"50", "54"}},
    {:"2m", "2 m", {"144", "148"}},
    {:"1.25m", "1.25 m", {"219", "225"}},
    {:"70cm", "70 cm", {"420", "450"}},
    {:"33cm", "33 cm (902-928 MHz)", {"902", "928"}},
    {:"23cm", "23 cm", {"1240", "1300"}},
    {:"13cm", "13 cm", {"2300", "2450"}},
    {:"9cm", "9 cm", {"3300", "3450"}},
    {:"5cm", "5 cm", {"5650", "5925"}},
    {:"3cm", "3 cm", {"10000", "10500"}},
    {:gmrs_frs, "GMRS/FRS", {"462.55", "467.725"}},
    {:noaa, "NOAA Weather", {"162.4", "162.55"}},
    {:other, "Other", nil}
  ]

  @keys Enum.map(@bands, &elem(&1, 0))
  @labels Map.new(@bands, fn {key, label, _range} -> {key, label} end)
  @ranks @keys |> Enum.with_index() |> Map.new()
  @ranges for {key, _label, {low, high}} <- @bands,
              into: %{},
              do: {key, {Decimal.new(low), Decimal.new(high)}}

  @doc "Every band key, in display order."
  @spec keys() :: [atom()]
  def keys, do: @keys

  @doc "The name shown for a band."
  @spec label(atom()) :: String.t()
  def label(key), do: Map.fetch!(@labels, key)

  @doc "The band's place in the display order."
  @spec rank(atom()) :: non_neg_integer()
  def rank(key), do: Map.fetch!(@ranks, key)

  @doc "The band's lowest and highest frequency in MHz, or nil when it has no limits."
  @spec range(atom()) :: {Decimal.t(), Decimal.t()} | nil
  def range(key), do: Map.get(@ranges, key)

  @doc "`{label, key}` pairs for a select."
  @spec options() :: [{String.t(), atom()}]
  def options, do: Enum.map(@keys, &{label(&1), &1})
end
