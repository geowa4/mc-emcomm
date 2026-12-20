defmodule McEmcommWeb.ClientIP do
  @moduledoc """
  The visitor's address as a string, for the sightings record and the MCP
  rate limiter.

  Proxy headers are trusted only from a loopback peer, which is how the
  Cloudflare Tunnel (`cloudflared`) reaches the app on the stage host. A
  remote client cannot spoof `CF-Connecting-IP` because its peer address is
  never loopback. Order: `CF-Connecting-IP` (loopback peer only), then
  `Fly-Client-IP`, then the first `X-Forwarded-For` address when
  `:forwarded_for?` is true, then the socket peer.
  """

  import Plug.Conn

  @spec from_conn(Plug.Conn.t(), keyword()) :: String.t()
  def from_conn(conn, opts \\ []) do
    forwarded_for? = Keyword.get(opts, :forwarded_for?, false)

    header_ip(conn, loopback_header(conn, "cf-connecting-ip")) ||
      header_ip(conn, "fly-client-ip") ||
      (forwarded_for? && first_forwarded_for(conn)) ||
      peer_ip(conn)
  end

  @doc "True when the socket peer is a loopback address (IPv4 127/8 or IPv6 ::1)."
  @spec loopback?(Plug.Conn.t()) :: boolean()
  def loopback?(%Plug.Conn{remote_ip: {127, _, _, _}}), do: true
  def loopback?(%Plug.Conn{remote_ip: {0, 0, 0, 0, 0, 0, 0, 1}}), do: true
  def loopback?(_conn), do: false

  defp loopback_header(conn, header) do
    if loopback?(conn), do: header
  end

  defp header_ip(_conn, nil), do: nil

  defp header_ip(conn, header) do
    case get_req_header(conn, header) do
      [value | _] -> presence(String.trim(value))
      [] -> nil
    end
  end

  defp first_forwarded_for(conn) do
    case get_req_header(conn, "x-forwarded-for") do
      [value | _] -> value |> String.split(",") |> List.first() |> String.trim() |> presence()
      [] -> nil
    end
  end

  defp presence(""), do: nil
  defp presence(value), do: value

  defp peer_ip(conn), do: conn.remote_ip |> :inet.ntoa() |> to_string()
end
