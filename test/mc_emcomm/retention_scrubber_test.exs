defmodule McEmcomm.RetentionScrubberTest do
  use McEmcomm.DataCase, async: true

  import ExUnit.CaptureLog

  alias McEmcomm.McEmcommFixtures
  alias McEmcomm.OAuth.AuthorizationCode
  alias McEmcomm.OAuth.Token
  alias McEmcomm.OAuthFixtures
  alias McEmcomm.RetentionScrubber

  defp start_scrubber(opts) do
    pid = start_supervised!({RetentionScrubber, opts})
    Ecto.Adapters.SQL.Sandbox.allow(McEmcomm.Repo, self(), pid)
    pid
  end

  # Answers only once the run is done, and exits here if it crashed.
  defp run(pid) do
    send(pid, :scrub)
    :sys.get_state(pid)
  end

  test "purges expired authorization codes and tokens and keeps the rest" do
    user = McEmcommFixtures.member_fixture().user
    client = OAuthFixtures.public_client_fixture()
    now = DateTime.utc_now(:second)

    OAuthFixtures.authorization_code_fixture(user, client)
    OAuthFixtures.tokens_fixture(user)
    Repo.update_all(AuthorizationCode, set: [expires_at: DateTime.add(now, -2, :day)])
    Repo.update_all(Token, set: [expires_at: DateTime.add(now, -2, :day)])

    OAuthFixtures.authorization_code_fixture(user, client)
    OAuthFixtures.tokens_fixture(user)

    run(start_scrubber(interval_ms: :timer.hours(24)))

    assert [code] = Repo.all(AuthorizationCode)
    assert DateTime.after?(code.expires_at, now)
    assert [_, _] = tokens = Repo.all(Token)
    assert Enum.all?(tokens, &DateTime.after?(&1.expires_at, now))
  end

  test "a task that fails stops neither the others nor the next run" do
    test_pid = self()

    log =
      capture_log(fn ->
        pid =
          start_scrubber(
            interval_ms: 10,
            tasks: [
              raises: fn -> raise "boom" end,
              exits: fn -> exit(:gone) end,
              throws: fn -> throw(:ball) end,
              works: fn -> send(test_pid, :worked) end
            ]
          )

        assert_receive :worked, 1_000
        assert_receive :worked, 1_000
        assert Process.alive?(pid)
        stop_supervised!(RetentionScrubber)
      end)

    assert log =~ "Retention task raises failed"
    assert log =~ "Retention task exits failed"
    assert log =~ "Retention task throws failed"
  end

  test "the application's scrubber runs all three tasks" do
    state = :sys.get_state(start_scrubber(name: :scrubber_defaults))

    assert state.interval_ms == :timer.hours(1)
    assert Keyword.keys(state.tasks) == [:sightings, :authorization_codes, :tokens]
  end
end
