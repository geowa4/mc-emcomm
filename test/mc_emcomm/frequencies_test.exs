defmodule McEmcomm.FrequenciesTest do
  use McEmcomm.DataCase, async: true

  import McEmcomm.McEmcommFixtures

  alias McEmcomm.Frequencies
  alias McEmcomm.Frequencies.Band
  alias McEmcomm.Frequencies.Frequency

  @valid %{band: "2m", channel_name: "Test", mode: "A", rx_frequency: "146.52"}

  defp errors(attrs) do
    %Frequency{} |> Frequencies.change_frequency(Map.merge(@valid, attrs)) |> errors_on()
  end

  test "a frequency must lie in its band, edges included" do
    assert errors(%{}) == %{}
    assert errors(%{rx_frequency: "144"}) == %{}
    assert errors(%{rx_frequency: "148"}) == %{}

    assert errors(%{rx_frequency: "148.0001"}) == %{
             rx_frequency: ["must be from 144 to 148 MHz for 2 m"]
           }

    assert errors(%{band: "33cm", rx_frequency: "915"}) == %{}
    assert errors(%{band: "gmrs_frs", rx_frequency: "462.5625"}) == %{}
    assert errors(%{band: "noaa", rx_frequency: "162.55"}) == %{}
    assert errors(%{band: "other", rx_frequency: "155.16"}) == %{}
  end

  test "every band but Other has a range in order" do
    for band <- Band.keys() -- [:other] do
      {low, high} = Band.range(band)
      assert Decimal.lt?(low, high)
    end

    assert Band.range(:other) == nil
  end

  test "more than four decimals are refused, not rounded" do
    assert %{rx_frequency: ["must have at most four decimals"]} =
             errors(%{rx_frequency: "146.52005"})

    assert %{tx_frequency: ["must have at most four decimals"]} =
             errors(%{tx_frequency: "146.52005"})

    assert errors(%{rx_frequency: "146.520000"}) == %{}
  end

  test "only Other may leave the receive frequency blank" do
    assert %{rx_frequency: ["can't be blank"]} = errors(%{rx_frequency: ""})
    assert errors(%{band: "other", rx_frequency: ""}) == %{}
    assert %{band: ["can't be blank"]} = errors(%{band: ""})
  end

  test "transmit may be in another band but must be a frequency" do
    assert errors(%{tx_frequency: "446.0"}) == %{}
    assert %{tx_frequency: [_]} = errors(%{tx_frequency: "0"})
    assert %{tx_frequency: [_]} = errors(%{tx_frequency: "abc"})
  end

  test "text that would not fit is refused" do
    assert %{remarks: [_]} = errors(%{remarks: String.duplicate("a", 201)})
    assert %{channel_name: [_]} = errors(%{channel_name: String.duplicate("a", 101)})
  end

  test "lists by band, then frequency by value, then name" do
    frequency_fixture(%{band: :other, channel_name: "Talkgroup", rx_frequency: nil})
    frequency_fixture(%{band: :other, channel_name: "Marine", rx_frequency: "156.8"})
    frequency_fixture(%{band: :"33cm", channel_name: "Mesh", rx_frequency: "906.875"})
    frequency_fixture(%{channel_name: "b", rx_frequency: "146.52"})
    frequency_fixture(%{channel_name: "A", rx_frequency: "146.52"})
    frequency_fixture(%{channel_name: "Low", rx_frequency: "145.19"})

    assert Enum.map(Frequencies.list_frequencies(), & &1.channel_name) ==
             ~w(Low A b Mesh Marine Talkgroup)
  end

  test "deleting twice is not an error" do
    frequency = frequency_fixture()
    assert {:ok, _} = Frequencies.delete_frequency(frequency)
    assert {:ok, _} = Frequencies.delete_frequency(frequency)
    assert Frequencies.get_frequency(frequency.id) == nil
  end
end
