defmodule McEmcommWeb.ClientTime do
  @moduledoc """
  The visitor's clock, from the UTC offset the browser reports when the socket
  connects (`assets/js/app.js`).
  """

  import Phoenix.LiveView, only: [get_connect_params: 1]

  @doc "Minutes east of UTC, or 0 when unknown. Call it in `mount/3`."
  @spec tz_offset(Phoenix.LiveView.Socket.t()) :: integer()
  def tz_offset(socket) do
    case get_connect_params(socket) do
      %{"tz_offset_minutes" => offset} when is_integer(offset) and offset in -840..840 -> offset
      _ -> 0
    end
  end

  @doc "What the visitor's clock shows now. The zone still reads UTC, so use it only for display."
  @spec now(integer()) :: DateTime.t()
  def now(tz_offset), do: DateTime.utc_now(:second) |> DateTime.add(tz_offset, :minute)
end
