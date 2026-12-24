defmodule McEmcomm.RetentionScrubberTest do
  use McEmcomm.DataCase, async: true

  alias McEmcomm.RetentionScrubber

  test "starts, and running a scrub cycle does not crash" do
    pid = start_supervised!({RetentionScrubber, interval_ms: :timer.hours(24)})
    Ecto.Adapters.SQL.Sandbox.allow(McEmcomm.Repo, self(), pid)

    send(pid, :scrub)
    # Answers only once the scrub is done, and exits here if it crashed.
    assert %{interval_ms: _} = :sys.get_state(pid)
  end
end
