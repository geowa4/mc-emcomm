defmodule McEmcomm.DeployWorkflowTest do
  # A repository lint rather than a unit test. The Fly.io deployment is gone:
  # stage deploys to the Sprite are manual (DEPLOY.md § Sprite stage). This
  # guards against a workflow quietly reintroducing a Fly deploy, a Fly
  # variable or secret, or an automatic deploy trigger.
  use ExUnit.Case, async: true

  @forbidden ~w(flyctl FLY_APP FLY_API_TOKEN fly.toml fly.dev dev.monroecountyemcomm.org)
  @deploy_triggers ~w(push workflow_run schedule)

  test "no workflow references the removed Fly.io deployment" do
    workflows = Path.wildcard(".github/workflows/*.yml")
    assert workflows != []

    for path <- workflows, token <- @forbidden do
      refute File.read!(path) =~ token, "#{path} must not contain #{token}"
    end
  end

  test "no workflow deploys automatically" do
    for path <- Path.wildcard(".github/workflows/deploy*.yml"),
        trigger <- @deploy_triggers do
      refute File.read!(path) =~ ~r/^on:[\s\S]*^\s{2}#{trigger}:/m,
             "#{path} is a deploy workflow and must not trigger on #{trigger}"
    end
  end
end
