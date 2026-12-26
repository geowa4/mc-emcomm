defmodule McEmcomm.Callsigns.HamDB do
  @moduledoc "Reads a HamDB answer (§34)."

  alias McEmcomm.Callsigns.License

  @classes %{
    "N" => :novice,
    "T" => :technician,
    "P" => :technician,
    "G" => :general,
    "A" => :advanced,
    "E" => :amateur_extra
  }

  # Cancelled and terminated licenses. An expired one ("E") is still a record,
  # which its expiration date describes.
  @gone ~w(C T)

  @spec parse(term(), String.t()) :: {:ok, License.t()} | :not_found | :unavailable
  def parse(%{"hamdb" => %{"messages" => %{"status" => "NOT_FOUND"}}}, _call_sign),
    do: :not_found

  def parse(
        %{"hamdb" => %{"messages" => %{"status" => "OK"}, "callsign" => %{} = record}},
        call_sign
      ) do
    if record["status"] in @gone, do: :not_found, else: {:ok, license(record, call_sign)}
  end

  def parse(_body, _call_sign), do: :unavailable

  # A club has a name and no first name.
  defp license(record, call_sign) do
    kind = if License.text(record["fname"]), do: :person, else: :club

    %License{
      call_sign: call_sign,
      kind: kind,
      source: :hamdb,
      name: name(kind, record),
      license_class: @classes[record["class"]],
      expires_on: License.date(record["expires"]),
      address: address(record),
      point: License.point(record["lat"], record["lon"])
    }
  end

  defp name(:club, record), do: License.text(record["name"])

  defp name(:person, record) do
    ~w(fname mi name suffix)
    |> Enum.map_join(" ", &(License.text(record[&1]) || ""))
    |> License.person_name()
  end

  defp address(record) do
    region =
      ~w(state zip) |> Enum.map_join(" ", &(License.text(record[&1]) || "")) |> License.text()

    country = License.text(record["country"])
    country = if country != "United States", do: country

    [License.text(record["addr1"]), License.text(record["addr2"]), region, country]
    |> Enum.reject(&is_nil/1)
    |> Enum.join(", ")
    |> License.text()
  end
end
