defmodule McEmcommWeb.ClientIPTest do
  use ExUnit.Case, async: true

  import Plug.Conn

  alias McEmcommWeb.ClientIP

  defp conn_from(peer, headers \\ []) do
    conn = Plug.Test.conn(:get, "/")
    conn = %{conn | remote_ip: peer}
    Enum.reduce(headers, conn, fn {k, v}, acc -> put_req_header(acc, k, v) end)
  end

  describe "CF-Connecting-IP" do
    test "is read when the peer is IPv4 loopback (cloudflared on the host)" do
      conn = conn_from({127, 0, 0, 1}, [{"cf-connecting-ip", "198.51.100.7"}])
      assert ClientIP.from_conn(conn) == "198.51.100.7"
    end

    test "is read when the peer is IPv6 loopback" do
      conn = conn_from({0, 0, 0, 0, 0, 0, 0, 1}, [{"cf-connecting-ip", "2001:db8::7"}])
      assert ClientIP.from_conn(conn) == "2001:db8::7"
    end

    test "is ignored from a remote peer, which keeps its socket address" do
      conn = conn_from({203, 0, 113, 9}, [{"cf-connecting-ip", "198.51.100.7"}])
      assert ClientIP.from_conn(conn) == "203.0.113.9"
    end

    test "is ignored from a remote peer even when Fly-Client-IP is present" do
      conn =
        conn_from({203, 0, 113, 9}, [
          {"cf-connecting-ip", "198.51.100.7"},
          {"fly-client-ip", "192.0.2.1"}
        ])

      assert ClientIP.from_conn(conn) == "192.0.2.1"
    end

    test "an empty header falls through to the next source" do
      conn = conn_from({127, 0, 0, 1}, [{"cf-connecting-ip", "  "}])
      assert ClientIP.from_conn(conn) == "127.0.0.1"
    end
  end

  describe "fallbacks" do
    test "Fly-Client-IP is read from any peer when no CF header is present" do
      conn = conn_from({10, 0, 0, 5}, [{"fly-client-ip", "192.0.2.1"}])
      assert ClientIP.from_conn(conn) == "192.0.2.1"
    end

    test "X-Forwarded-For is read only when asked for, and takes the first address" do
      conn = conn_from({10, 0, 0, 5}, [{"x-forwarded-for", "192.0.2.4, 10.0.0.1"}])
      assert ClientIP.from_conn(conn) == "10.0.0.5"
      assert ClientIP.from_conn(conn, forwarded_for?: true) == "192.0.2.4"
    end

    test "the socket peer is the last resort" do
      assert ClientIP.from_conn(conn_from({192, 0, 2, 10})) == "192.0.2.10"
    end
  end

  describe "loopback?/1" do
    test "recognises IPv4 127/8 and IPv6 ::1 only" do
      assert ClientIP.loopback?(conn_from({127, 1, 2, 3}))
      assert ClientIP.loopback?(conn_from({0, 0, 0, 0, 0, 0, 0, 1}))
      refute ClientIP.loopback?(conn_from({10, 0, 0, 1}))
      refute ClientIP.loopback?(conn_from({0, 0, 0, 0, 0, 0, 0, 2}))
    end
  end
end
