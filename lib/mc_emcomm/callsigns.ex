defmodule McEmcomm.Callsigns do
  @moduledoc """
  Looks a call sign up in license records (§34): callook.info for US call
  signs, with HamDB standing in when it cannot answer, and HamDB alone for
  the rest.

  A match shows that a call sign is licensed, not that whoever typed it holds
  it. A lookup calls a third party and can take seconds, so nothing may wait
  on one before saving. `lookup/1` asks the services and returns the whole
  record, address included, for a member's own profile. `identify/1` is for
  showing who a station is: it is cached, and it never carries an address or
  coordinates.
  """

  alias McEmcomm.Callsigns.Cache
  alias McEmcomm.Callsigns.Callook
  alias McEmcomm.Callsigns.HamDB
  alias McEmcomm.Callsigns.License

  @type answer :: {:ok, License.t()} | :not_found | :unavailable | :invalid

  # A prefix, a digit, and a suffix of letters: "W1AW", "2E0ABC", "VE3XYZ".
  @call_sign ~r/\A(?=.{3,8}\z)[A-Z0-9]{1,3}[0-9][A-Z]{1,4}\z/
  @us_call_sign ~r/\A(A[A-L]|[KNW][A-Z]?)[0-9][A-Z]{1,3}\z/

  @day_ms :timer.hours(24)
  # A new license or a renewal may be missing from an answer for a while.
  @brief_ms :timer.hours(1)

  @doc """
  The call sign to look up: trimmed, upcased, and without a portable suffix or
  prefix ("/P", "VE3/") or an APRS SSID ("-7"). `nil` when what is left is not
  shaped like a call sign.
  """
  @spec normalize(term()) :: String.t() | nil
  def normalize(input) when is_binary(input) do
    if String.valid?(input) do
      input
      |> String.trim()
      |> String.upcase()
      |> String.replace(~r/-[0-9]{1,2}\z/, "")
      |> String.split("/", trim: true)
      |> Enum.filter(&Regex.match?(@call_sign, &1))
      |> Enum.max_by(&String.length/1, fn -> nil end)
    end
  end

  def normalize(_input), do: nil

  @doc "Whether a normalized call sign was issued by the FCC."
  @spec us?(String.t()) :: boolean()
  def us?(call_sign), do: Regex.match?(@us_call_sign, call_sign)

  @doc """
  Asks the services about a call sign. `:unavailable` means that neither could
  answer, which includes HamDB not knowing a US call sign while standing in:
  a new license may not have reached it yet.
  """
  @spec lookup(term()) :: answer()
  def lookup(input) do
    case normalize(input) do
      nil -> :invalid
      call_sign -> if us?(call_sign), do: us_lookup(call_sign), else: hamdb(call_sign)
    end
  end

  @doc "Who a call sign is licensed to, without address or coordinates."
  @spec identify(term()) :: answer()
  def identify(input) do
    case normalize(input) do
      nil -> :invalid
      call_sign -> cached(call_sign)
    end
  end

  defp cached(call_sign) do
    case Cache.fetch(call_sign) do
      {:ok, answer} ->
        answer

      :error ->
        answer = call_sign |> lookup() |> without_location()
        if ttl = ttl(answer), do: Cache.put(call_sign, answer, ttl)
        answer
    end
  end

  defp without_location({:ok, license}), do: {:ok, %{license | address: nil, point: nil}}
  defp without_location(answer), do: answer

  defp ttl({:ok, %License{source: :hamdb, call_sign: call_sign}}),
    do: if(us?(call_sign), do: @brief_ms, else: @day_ms)

  defp ttl({:ok, _license}), do: @day_ms
  defp ttl(:not_found), do: @brief_ms
  defp ttl(:unavailable), do: nil

  # "Not found" from callook.info is trusted: HamDB may still list a record
  # that has since lapsed.
  defp us_lookup(call_sign) do
    case callook(call_sign) do
      :unavailable -> stand_in(call_sign)
      answer -> answer
    end
  end

  defp stand_in(call_sign) do
    case hamdb(call_sign) do
      {:ok, license} -> {:ok, license}
      _not_found_or_unavailable -> :unavailable
    end
  end

  defp callook(call_sign) do
    case client().fetch(:callook, call_sign) do
      {:ok, body} -> Callook.parse(body, call_sign)
      {:error, _reason} -> :unavailable
    end
  end

  defp hamdb(call_sign) do
    case client().fetch(:hamdb, call_sign) do
      {:ok, body} -> HamDB.parse(body, call_sign)
      {:error, _reason} -> :unavailable
    end
  end

  defp client, do: Application.get_env(:mc_emcomm, :callsign_client, McEmcomm.Callsigns.HTTP)
end
