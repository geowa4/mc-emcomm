defmodule McEmcomm.DeployWorkflowTest do
  # A repository lint rather than a unit test. Stage deploys to the
  # DigitalOcean droplet are manual (DEPLOY.md); this guards against a
  # workflow quietly adding an automatic deploy trigger.
  use ExUnit.Case, async: true

  @deploy_triggers ~w(push workflow_run schedule)

  test "no workflow deploys automatically" do
    for path <- Path.wildcard(".github/workflows/deploy*.yml"),
        trigger <- @deploy_triggers do
      refute File.read!(path) =~ ~r/^on:[\s\S]*^\s{2}#{trigger}:/m,
             "#{path} is a deploy workflow and must not trigger on #{trigger}"
    end
  end
end
