defmodule McEmcomm.Callsigns.License do
  @moduledoc """
  A license record in one shape, whichever service answered (§34), and the
  conversions the two share. The services' answers are untrusted input:
  anything missing or malformed becomes `nil`, never an exception, which
  would carry the record into the log.
  """

  @enforce_keys [:call_sign, :kind, :source]
  defstruct [:call_sign, :kind, :source, :name, :license_class, :expires_on, :address, :point]

  @type t :: %__MODULE__{
          call_sign: String.t(),
          # Clubs and other stations without a person as licensee.
          kind: :person | :club,
          source: :callook | :hamdb,
          name: String.t() | nil,
          license_class: atom() | nil,
          expires_on: Date.t() | nil,
          address: String.t() | nil,
          point: Geo.Point.t() | nil
        }

  @doc """
  Whether the license has passed its expiration date. It can still be listed
  then, during the FCC's two-year renewal grace period, when operating is not
  allowed.
  """
  @spec expired?(t(), Date.t()) :: boolean()
  def expired?(license, today \\ Date.utc_today())
  def expired?(%__MODULE__{expires_on: nil}, _today), do: false

  def expired?(%__MODULE__{expires_on: expires_on}, today),
    do: Date.compare(expires_on, today) == :lt

  @doc "A non-blank string, trimmed, or `nil`."
  @spec text(term()) :: String.t() | nil
  def text(value) when is_binary(value) do
    case value |> String.split() |> Enum.join(" ") do
      "" -> nil
      text -> text
    end
  end

  def text(_value), do: nil

  @doc ~S(Parses the "MM/DD/YYYY" both services use.)
  @spec date(term()) :: Date.t() | nil
  def date(<<month::binary-2, "/", day::binary-2, "/", year::binary-4>>) do
    case Date.from_iso8601("#{year}-#{month}-#{day}") do
      {:ok, date} -> date
      {:error, _reason} -> nil
    end
  end

  def date(_value), do: nil

  @doc "A point from a latitude and longitude given as strings."
  @spec point(term(), term()) :: Geo.Point.t() | nil
  def point(latitude, longitude) do
    with {lat, ""} when lat >= -90 and lat <= 90 <- float(latitude),
         {lng, ""} when lng >= -180 and lng <= 180 <- float(longitude),
         true <- lat != 0 or lng != 0 do
      %Geo.Point{coordinates: {lng, lat}, srid: 4326}
    else
      _missing -> nil
    end
  end

  defp float(value) when is_binary(value), do: Float.parse(value)
  defp float(_value), do: nil

  @doc """
  A person's name as they might type it: "DOE, JANE Q" is turned around, and a
  name in capitals is recapitalized.
  """
  @spec person_name(term()) :: String.t() | nil
  def person_name(value) do
    with name when is_binary(name) <- text(value) do
      name |> first_name_first() |> recapitalize()
    end
  end

  defp first_name_first(name) do
    case String.split(name, ",", parts: 2) do
      [last, first] -> String.trim("#{String.trim(first)} #{String.trim(last)}")
      [name] -> name
    end
  end

  defp recapitalize(name) do
    if name == String.upcase(name),
      do: Regex.replace(~r/\p{L}+/u, name, &capitalize_word/1),
      else: name
  end

  defp capitalize_word(word) when word in ~w(II III IV), do: word
  defp capitalize_word("MC" <> rest) when rest != "", do: "Mc" <> String.capitalize(rest)
  defp capitalize_word(word), do: String.capitalize(word)
end
