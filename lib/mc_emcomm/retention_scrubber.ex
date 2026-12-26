defmodule McEmcomm.RetentionScrubber do
  @moduledoc """
  Periodic retention tasks. A supervised GenServer on a timer — explicitly NOT
  Oban or any other background job framework, per the spec's non-goals.

  Every `@interval_ms` it:

    * scrubs sightings whose `visited_at` is older than
      `MC_EMCOMM_SIGHTING_RAW_RETENTION_DAYS` days, nulling raw identity/visit
      and geolocation columns and setting `scrubbed_at` (§20,
      `McEmcomm.Sightings.scrub_before/1`);
    * deletes the connector's expired authorization codes and tokens (§28,
      `McEmcomm.OAuth.AuthorizationCodes.purge_expired/0` and
      `McEmcomm.OAuth.Tokens.purge_expired/0`).

  A task that fails is logged, and neither the other tasks nor the next run
  are affected.
  """

  use GenServer

  alias McEmcomm.OAuth.AuthorizationCodes
  alias McEmcomm.OAuth.Tokens

  require Logger

  @interval_ms :timer.hours(1)

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  @impl true
  def init(opts) do
    state = %{
      interval_ms: Keyword.get(opts, :interval_ms, @interval_ms),
      tasks: Keyword.get_lazy(opts, :tasks, &default_tasks/0)
    }

    schedule(state.interval_ms)
    {:ok, state}
  end

  @impl true
  def handle_info(:scrub, state) do
    Enum.each(state.tasks, &run_task/1)
    schedule(state.interval_ms)
    {:noreply, state}
  end

  defp schedule(interval_ms), do: Process.send_after(self(), :scrub, interval_ms)

  defp default_tasks do
    [
      sightings: &scrub_sightings/0,
      authorization_codes: &AuthorizationCodes.purge_expired/0,
      tokens: &Tokens.purge_expired/0
    ]
  end

  defp run_task({name, task}) do
    task.()
  catch
    kind, reason ->
      Logger.error(
        "Retention task #{name} failed: " <> Exception.format(kind, reason, __STACKTRACE__)
      )
  end

  defp scrub_sightings do
    retention_days = Application.fetch_env!(:mc_emcomm, :sighting_raw_retention_days)
    cutoff = DateTime.add(DateTime.utc_now(), -retention_days, :day)

    Logger.info("Scrubbing sighting telemetry visited before #{DateTime.to_iso8601(cutoff)}")
    McEmcomm.Sightings.scrub_before(cutoff)
  end
end
