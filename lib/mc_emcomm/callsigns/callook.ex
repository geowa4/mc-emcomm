defmodule McEmcomm.Callsigns.Callook do
  @moduledoc "Reads a callook.info answer (§34)."

  alias McEmcomm.Callsigns.License

  @classes %{
    "NOVICE" => :novice,
    "TECHNICIAN" => :technician,
    "TECHNICIAN PLUS" => :technician,
    "GENERAL" => :general,
    "ADVANCED" => :advanced,
    "EXTRA" => :amateur_extra
  }

  @doc """
  `:unavailable` for anything but a record or a definite "no such license",
  `UPDATING` (its daily reload) included.
  """
  @spec parse(term(), String.t()) :: {:ok, License.t()} | :not_found | :unavailable
  def parse(%{"status" => "VALID"} = body, call_sign) do
    kind = if body["type"] == "PERSON", do: :person, else: :club
    address = section(body, "address")
    location = section(body, "location")

    {:ok,
     %License{
       call_sign: call_sign,
       kind: kind,
       source: :callook,
       name: name(kind, body["name"]),
       license_class: @classes[section(body, "current")["operClass"]],
       expires_on: License.date(section(body, "otherInfo")["expiryDate"]),
       address: address(address),
       point: License.point(location["latitude"], location["longitude"])
     }}
  end

  def parse(%{"status" => "INVALID"}, _call_sign), do: :not_found
  def parse(_body, _call_sign), do: :unavailable

  defp section(body, key) do
    case body[key] do
      %{} = section -> section
      _ -> %{}
    end
  end

  defp name(:person, name), do: License.person_name(name)
  defp name(:club, name), do: License.text(name)

  defp address(address) do
    [address["line1"], address["line2"]]
    |> Enum.map(&License.text/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.join(", ")
    |> License.text()
  end
end
