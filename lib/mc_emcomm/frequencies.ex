defmodule McEmcomm.Frequencies do
  @moduledoc """
  The frequencies the group can use, kept by administrators and printed as an
  ICS 217A (§35). A radio plan copies what it needs from here
  (`McEmcomm.Operations.add_radio_plan_channels/3`), so changing or deleting a
  frequency never changes a plan.
  """

  alias McEmcomm.Frequencies.Band
  alias McEmcomm.Frequencies.Frequency
  alias McEmcomm.Repo

  @doc "Every frequency, by band, then receive frequency (those without one last), then name."
  @spec list_frequencies() :: [Frequency.t()]
  def list_frequencies, do: Frequency |> Repo.all() |> sort()

  @doc "Orders frequencies as `list_frequencies/0` does."
  @spec sort([Frequency.t()]) :: [Frequency.t()]
  def sort(frequencies) do
    Enum.sort_by(frequencies, fn f ->
      {Band.rank(f.band), sortable(f.rx_frequency), String.downcase(f.channel_name), f.id}
    end)
  end

  # Decimals do not compare by value as terms. An atom sorts after any number.
  defp sortable(nil), do: :none
  defp sortable(mhz), do: Decimal.to_float(mhz)

  @doc "The frequency, or `nil` for an unknown id."
  def get_frequency(id), do: Repo.get(Frequency, id)

  def change_frequency(%Frequency{} = frequency, attrs \\ %{}) do
    Frequency.changeset(frequency, attrs)
  end

  def create_frequency(attrs) do
    %Frequency{} |> Frequency.changeset(attrs) |> Repo.insert()
  end

  def update_frequency(%Frequency{} = frequency, attrs) do
    frequency |> Frequency.changeset(attrs) |> Repo.update()
  end

  @doc "Deletes the frequency. One already deleted is not an error."
  def delete_frequency(%Frequency{} = frequency), do: Repo.delete(frequency, allow_stale: true)
end
