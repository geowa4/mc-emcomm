defmodule McEmcomm.OAuth.ClientMetadata.HTTPTest do
  use ExUnit.Case, async: true

  alias McEmcomm.OAuth.ClientMetadata.Address
  alias McEmcomm.OAuth.ClientMetadata.HTTP

  defmodule Server do
    @behaviour Plug
    import Plug.Conn

    @impl true
    def init(opts), do: opts

    @impl true
    def call(%{path_info: ["ok"]} = conn, _opts) do
      [host] = get_req_header(conn, "host")
      json(conn, 200, ~s({"host":"#{host}"}))
    end

    def call(%{path_info: ["redirect"]} = conn, _opts) do
      conn |> put_resp_header("location", "/ok") |> json(302, "{}")
    end

    def call(%{path_info: ["html"]} = conn, _opts) do
      conn |> put_resp_content_type("text/html") |> send_resp(200, "{}")
    end

    def call(%{path_info: ["large"]} = conn, _opts) do
      conn = conn |> put_resp_content_type("application/json") |> send_chunked(200)

      Enum.reduce_while(1..100, conn, fn _, conn ->
        case chunk(conn, String.duplicate(" ", 1024)) do
          {:ok, conn} -> {:cont, conn}
          {:error, _} -> {:halt, conn}
        end
      end)
    end

    def call(%{path_info: ["slow"]} = conn, _opts) do
      conn = conn |> put_resp_content_type("application/json") |> send_chunked(200)

      # Each piece arrives well inside the deadline; all of them do not.
      Enum.reduce_while(1..20, conn, fn _, conn ->
        # The server is being slow on purpose; nothing is synchronized by this.
        # credo:disable-for-next-line McEmcomm.Credo.Boundaries
        Process.sleep(50)

        case chunk(conn, " ") do
          {:ok, conn} -> {:cont, conn}
          {:error, _} -> {:halt, conn}
        end
      end)
    end

    defp json(conn, status, body) do
      conn |> put_resp_content_type("application/json") |> send_resp(status, body)
    end
  end

  setup_all do
    server =
      start_supervised!({Bandit, plug: Server, ip: {127, 0, 0, 1}, port: 0, startup_log: false})

    {:ok, {_, port}} = ThousandIsland.listener_info(server)

    %{
      opts: [
        scheme: :http,
        port: port,
        resolve: fn "client.example", _timeout -> [{127, 0, 0, 1}] end,
        allowed?: fn _ -> true end
      ]
    }
  end

  defp fetch(path, opts), do: HTTP.fetch("https://client.example" <> path, opts)

  test "connects to the resolved address under the URL's host name", %{opts: opts} do
    assert {:ok, body} = fetch("/ok", opts)
    assert body =~ ~s("host":"client.example)
  end

  test "follows no redirect and takes only JSON", %{opts: opts} do
    assert fetch("/redirect", opts) == {:error, {:status, 302}}
    assert fetch("/html", opts) == {:error, :not_json}
  end

  test "stops at the size cap and at the deadline", %{opts: opts} do
    assert fetch("/large", opts) == {:error, :too_large}
    assert {:error, reason} = fetch("/slow", Keyword.put(opts, :timeout, 200))
    assert reason == :timeout or match?(%Mint.TransportError{reason: :timeout}, reason)
  end

  test "holds a slow lookup to the same deadline", %{opts: opts} do
    # A resolver that never answers; nothing is synchronized by this.
    # credo:disable-for-next-line McEmcomm.Credo.Boundaries
    hang = fn _, _ -> Process.sleep(:infinity) end
    opts = Keyword.merge(opts, resolve: hang, timeout: 100)

    assert fetch("/ok", opts) == {:error, :timeout}
  end

  test "refuses a host with any address that is not public", %{opts: opts} do
    opts =
      opts
      |> Keyword.delete(:allowed?)
      |> Keyword.put(:resolve, fn _, _ -> [{93, 184, 215, 14}, {127, 0, 0, 1}] end)

    assert fetch("/ok", opts) == {:error, :forbidden_address}
    assert fetch("/ok", Keyword.put(opts, :resolve, fn _, _ -> [] end)) == {:error, :unresolved}
  end

  test "resolves the host itself and refuses loopback by default" do
    assert HTTP.fetch("https://localhost/c") == {:error, :forbidden_address}
  end

  test "only public unicast addresses are public" do
    for address <- ~w(93.184.215.14 8.8.8.8 172.32.0.1 100.128.0.1 2606:4700::1111 2001:4860::1) do
      assert public?(address), address
    end

    for address <-
          ~w(0.0.0.0 10.1.2.3 100.64.0.1 127.0.0.1 169.254.169.254 172.16.0.1 172.31.255.255
             192.168.1.1 198.18.0.1 203.0.113.5 224.0.0.1 255.255.255.255 :: ::1 fe80::1 fc00::1
             fd00:ec2::254 ff02::1 ::ffff:127.0.0.1 ::ffff:8.8.8.8 64:ff9b::7f00:1 2001::1
             2001:db8::1 2002:7f00:1::1 3fff::1) do
      refute public?(address), address
    end
  end

  defp public?(text) do
    {:ok, address} = :inet.parse_address(String.to_charlist(text))
    Address.public?(address)
  end
end
