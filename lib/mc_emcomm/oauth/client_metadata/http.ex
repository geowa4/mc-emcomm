defmodule McEmcomm.OAuth.ClientMetadata.HTTP do
  @moduledoc """
  Fetches a client ID metadata document from a URL the client chose
  (SPEC.md §28). The host is resolved here, every address it has must be
  public (`McEmcomm.OAuth.ClientMetadata.Address`), and the connection is made
  to the address that was checked, so a second DNS answer cannot redirect it.
  TLS is still verified against the host name. Redirects are not followed,
  one deadline covers the whole exchange, and the body is capped.

  This is Mint and not Req: Req keeps a connection pool per set of connect
  options, which here would be one per host a stranger names.
  """
  @behaviour McEmcomm.OAuth.ClientMetadata.Fetcher

  alias McEmcomm.OAuth.ClientMetadata.Address

  @timeout_ms 5_000
  @max_body_bytes 5 * 1024
  @max_header_bytes 16 * 1024

  @doc "The largest document accepted, in bytes."
  @spec max_body_bytes() :: pos_integer()
  def max_body_bytes, do: @max_body_bytes

  @impl true
  def fetch(url), do: fetch(url, [])

  @doc false
  # The options exist so that tests can read from a server on loopback.
  @spec fetch(String.t(), keyword()) :: {:ok, binary()} | {:error, term()}
  def fetch(url, opts) do
    timeout = Keyword.get(opts, :timeout, @timeout_ms)
    deadline = now() + timeout

    # Each step below has its own timeout; killing the task is what bounds
    # their sum.
    task =
      Task.Supervisor.async_nolink(McEmcomm.TaskSupervisor, fn ->
        read(URI.parse(url), deadline, opts)
      end)

    case Task.yield(task, timeout) || Task.shutdown(task, :brutal_kill) do
      {:ok, result} -> result
      {:exit, _reason} -> {:error, :failed}
      nil -> {:error, :timeout}
    end
  end

  defp read(uri, deadline, opts) do
    with {:ok, address} <- address(uri.host, deadline, opts),
         {:ok, conn} <- connect(address, uri, deadline, opts) do
      {conn, result} = get(conn, uri.path, deadline)
      # Req would keep a pool for every host a client names (see the moduledoc).
      # credo:disable-for-next-line McEmcomm.Credo.Boundaries
      Mint.HTTP.close(conn)
      result
    end
  end

  defp address(host, deadline, opts) do
    resolve = Keyword.get(opts, :resolve, &resolve/2)
    allowed? = Keyword.get(opts, :allowed?, &Address.public?/1)

    case resolve.(host, remaining(deadline)) do
      [] ->
        {:error, :unresolved}

      [first | _] = addresses ->
        if Enum.all?(addresses, allowed?),
          do: {:ok, first},
          else: {:error, :forbidden_address}
    end
  end

  # IPv4 first: a host need not have an IPv6 route.
  defp resolve(host, timeout) do
    Enum.flat_map([:inet, :inet6], fn family ->
      case :inet.getaddrs(String.to_charlist(host), family, timeout) do
        {:ok, addresses} -> addresses
        {:error, _} -> []
      end
    end)
  end

  defp connect(address, uri, deadline, opts) do
    ipv6? = tuple_size(address) == 8

    # Req would keep a pool for every host a client names (see the moduledoc).
    # credo:disable-for-next-line McEmcomm.Credo.Boundaries
    Mint.HTTP.connect(
      Keyword.get(opts, :scheme, :https),
      address,
      Keyword.get(opts, :port, uri.port),
      hostname: uri.host,
      mode: :passive,
      protocols: [:http1],
      max_header_list_size: @max_header_bytes,
      transport_opts: [timeout: remaining(deadline), inet6: ipv6?, inet4: not ipv6?]
    )
  end

  defp get(conn, path, deadline) do
    headers = [{"accept", "application/json"}, {"user-agent", "mc-emcomm"}]

    # Req would keep a pool for every host a client names (see the moduledoc).
    # credo:disable-for-next-line McEmcomm.Credo.Boundaries
    case Mint.HTTP.request(conn, "GET", path, headers, nil) do
      {:ok, conn, ref} -> receive_response(conn, ref, deadline, "")
      {:error, conn, reason} -> {conn, {:error, reason}}
    end
  end

  defp receive_response(conn, ref, deadline, body) do
    with left when left > 0 <- remaining(deadline),
         # Req would keep a pool for every host a client names (see the moduledoc).
         # credo:disable-for-next-line McEmcomm.Credo.Boundaries
         {:ok, conn, responses} <- Mint.HTTP.recv(conn, 0, left) do
      case Enum.reduce_while(responses, {:more, body}, &handle(&1, ref, &2)) do
        {:more, body} -> receive_response(conn, ref, deadline, body)
        result -> {conn, result}
      end
    else
      0 -> {conn, {:error, :timeout}}
      {:error, conn, reason, _responses} -> {conn, {:error, reason}}
    end
  end

  defp handle({:status, ref, 200}, ref, acc), do: {:cont, acc}
  defp handle({:status, ref, status}, ref, _acc), do: {:halt, {:error, {:status, status}}}

  defp handle({:headers, ref, headers}, ref, acc) do
    if json?(headers), do: {:cont, acc}, else: {:halt, {:error, :not_json}}
  end

  defp handle({:data, ref, data}, ref, {:more, body}) do
    if byte_size(body) + byte_size(data) <= @max_body_bytes,
      do: {:cont, {:more, body <> data}},
      else: {:halt, {:error, :too_large}}
  end

  defp handle({:done, ref}, ref, {:more, body}), do: {:halt, {:ok, body}}
  defp handle({:error, ref, reason}, ref, _acc), do: {:halt, {:error, reason}}

  defp json?(headers) do
    with {_, value} <- List.keyfind(headers, "content-type", 0),
         {:ok, "application", subtype, _params} <- Plug.Conn.Utils.media_type(value) do
      subtype == "json" or String.ends_with?(subtype, "+json")
    else
      _ -> false
    end
  end

  defp remaining(deadline), do: max(deadline - now(), 0)
  defp now, do: System.monotonic_time(:millisecond)
end
