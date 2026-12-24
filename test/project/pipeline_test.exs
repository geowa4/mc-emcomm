defmodule McEmcomm.Project.PipelineTest do
  # Files that must agree with one another: the toolchain pins, and the local
  # gate with CI.
  use ExUnit.Case, async: true

  @ci ".github/workflows/ci.yml"

  test "every toolchain pin names the versions in mise.toml" do
    mise = File.read!("mise.toml")
    [_, erlang] = Regex.run(~r/^erlang = "(.+)"$/m, mise)
    [_, elixir] = Regex.run(~r/^elixir = "(.+)"$/m, mise)
    [elixir_version, _otp] = String.split(elixir, "-otp-")

    ci = File.read!(@ci)
    assert pins(ci, ~r/otp-version: "(.+)"/) == [erlang]
    assert pins(ci, ~r/elixir-version: "(.+)"/) == [elixir_version]

    for script <- ~w(deploy/do/bootstrap.sh deploy/do/deploy.sh) do
      contents = File.read!(script)
      assert pins(contents, ~r/ERLANG_VERSION:-([^}]+)}/) == [erlang], script
      assert pins(contents, ~r/ELIXIR_VERSION:-([^}]+)}/) == [elixir], script
    end
  end

  test "CI and local development run the same PostGIS" do
    [ci] = pins(File.read!(@ci), ~r/image: (postgis\S+)/)
    assert File.read!("dev/mix/tasks/podman.up.ex") <> File.read!("dev/mix/podman.ex") =~ ci
  end

  test "mix prepush runs every mix step CI runs, and all of mix precommit" do
    aliases = Mix.Project.config()[:aliases]
    prepush = Enum.filter(aliases[:"prepush.ci"], &is_binary/1)
    [test_job, _dialyzer_job] = String.split(File.read!(@ci), "\n  dialyzer:")

    assert pins(test_job, ~r/run: mix (.+)/) -- prepush == []
    assert aliases[:precommit] -- ["test" | prepush] == []
  end

  defp pins(contents, regex) do
    regex |> Regex.scan(contents, capture: :all_but_first) |> List.flatten() |> Enum.uniq()
  end
end
