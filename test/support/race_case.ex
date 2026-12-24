defmodule McEmcomm.RaceCase do
  @moduledoc """
  Runs two operations at once on two real database connections, in a fixed
  order.

  `race/3` runs `first`, and starts `second` in another process right after
  the first query of `first` that matches `pattern`. `first` goes on once
  `second` has finished, or is waiting on a lock that `first` holds. So code
  that checks and then writes is overtaken between the two, and code that
  takes a lock is not: these tests can pass once the race is closed, whether
  by a lock, a conditional update, or a constraint.

  The sandbox gives a test one connection, on which nothing ever blocks, so
  these tests commit their rows and empty the tables afterwards. That is why
  they must not be `async`.
  """
  use ExUnit.CaseTemplate

  alias Ecto.Adapters.SQL.Sandbox
  alias McEmcomm.Repo

  @event [:mc_emcomm, :repo, :query]

  using do
    quote do
      import Ecto.Query
      import McEmcomm.RaceCase

      alias McEmcomm.Repo
    end
  end

  setup do
    :ok = Sandbox.checkout(Repo, sandbox: false)
    on_exit(fn -> Sandbox.unboxed_run(Repo, &empty_tables/0) end)
  end

  @doc "Returns `{result of first, result of second}`."
  @spec race(Regex.t(), (-> first), (-> second)) :: {first, second}
        when first: term(), second: term()
  def race(pattern, first, second) do
    ref = make_ref()
    config = %{id: {__MODULE__, ref}, ref: ref, pid: self(), pattern: pattern, second: second}

    :ok = :telemetry.attach(config.id, @event, &__MODULE__.handle_query/4, config)
    ExUnit.Callbacks.on_exit(fn -> :telemetry.detach(config.id) end)

    first_result = first.()

    receive do
      {^ref, task} -> {first_result, Task.await(task)}
    after
      0 -> flunk("no query matched #{inspect(pattern)}, so nothing raced; update the pattern")
    end
  end

  @doc false
  def handle_query(@event, _measurements, %{query: query}, %{pid: pid} = config) do
    if self() == pid and query =~ config.pattern do
      # Detached first, so the queries made while waiting do not match again.
      :telemetry.detach(config.id)
      task = Task.async(fn -> Sandbox.unboxed_run(Repo, config.second) end)
      wait_until_done_or_blocked(task)
      send(pid, {config.ref, task})
    end
  end

  defp wait_until_done_or_blocked(task) do
    if Process.alive?(task.pid) and not blocking_another_connection?() do
      receive do
      after
        5 -> wait_until_done_or_blocked(task)
      end
    end
  end

  defp blocking_another_connection? do
    %{rows: [[blocked?]]} =
      Repo.query!("""
      SELECT EXISTS (
        SELECT FROM pg_locks
        WHERE NOT granted AND pg_backend_pid() = ANY (pg_blocking_pids(pid))
      )
      """)

    blocked?
  end

  defp empty_tables do
    %{rows: rows} =
      Repo.query!("""
      SELECT quote_ident(tablename) FROM pg_tables
      WHERE schemaname = 'public' AND tablename NOT IN ('schema_migrations', 'spatial_ref_sys')
      """)

    Repo.query!("TRUNCATE #{Enum.map_join(rows, ", ", &hd/1)} CASCADE")
  end
end
