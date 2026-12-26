defmodule McEmcomm.Callsigns.Cache do
  @moduledoc """
  What `McEmcomm.Callsigns.identify/1` has already learned, on `:ets`, so that
  everyone watching a net does not ask the services about the same guest
  (§34). It holds only call signs someone looked up, and never an address or
  coordinates. The table is node-local, starts empty after a restart, and is
  owned by this process, which also sweeps expired entries once an hour.
  """
  use GenServer

  @table :mc_emcomm_callsign_cache
  @sweep_ms :timer.hours(1)

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @spec fetch(String.t(), integer()) :: {:ok, term()} | :error
  def fetch(call_sign, now_ms \\ now_ms()) do
    case :ets.lookup(@table, call_sign) do
      [{_call_sign, answer, expires_at}] when expires_at > now_ms -> {:ok, answer}
      _missing_or_expired -> :error
    end
  end

  @spec put(String.t(), term(), pos_integer(), integer()) :: :ok
  def put(call_sign, answer, ttl_ms, now_ms \\ now_ms()) do
    :ets.insert(@table, {call_sign, answer, now_ms + ttl_ms})
    :ok
  end

  @impl true
  def init(_opts) do
    :ets.new(@table, [:named_table, :public, :set, read_concurrency: true])
    schedule_sweep()
    {:ok, %{}}
  end

  @impl true
  def handle_info(:sweep, state) do
    :ets.select_delete(@table, [{{:_, :_, :"$1"}, [{:"=<", :"$1", now_ms()}], [true]}])
    schedule_sweep()
    {:noreply, state}
  end

  defp schedule_sweep, do: Process.send_after(self(), :sweep, @sweep_ms)

  defp now_ms, do: System.monotonic_time(:millisecond)
end
