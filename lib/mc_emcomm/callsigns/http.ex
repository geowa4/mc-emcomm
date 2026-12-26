defmodule McEmcomm.Callsigns.HTTP do
  @moduledoc """
  Asks callook.info or HamDB over HTTPS (§34). Each request gets two seconds
  in all and no retry: the caller has a second service to try, and a person
  waiting.
  """

  @behaviour McEmcomm.Callsigns.Client

  @deadline_ms 2_000
  # HamDB's terms require a descriptive application name in the URL.
  @app_name "monroe-county-emcomm"

  @impl true
  def fetch(service, call_sign) do
    url = url(service, call_sign)
    task = Task.Supervisor.async_nolink(McEmcomm.TaskSupervisor, fn -> get(url) end)

    case Task.yield(task, @deadline_ms) || Task.shutdown(task, :brutal_kill) do
      {:ok, result} -> result
      _timed_out_or_crashed -> {:error, :unreachable}
    end
  end

  defp url(:callook, call_sign), do: "https://callook.info/#{call_sign}/json"
  defp url(:hamdb, call_sign), do: "https://api.hamdb.org/v1/#{call_sign}/json/#{@app_name}"

  # The reason is dropped: a decoding error carries the body, address and all.
  defp get(url) do
    case Req.get(url,
           retry: false,
           receive_timeout: @deadline_ms,
           connect_options: [timeout: @deadline_ms],
           user_agent: @app_name
         ) do
      {:ok, %Req.Response{status: 200, body: %{} = body}} -> {:ok, body}
      _anything_else -> {:error, :unreachable}
    end
  end
end
