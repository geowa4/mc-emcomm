defmodule McEmcomm.DeployScriptsTest do
  # Repository lint for the DigitalOcean stage deployment (deploy/do, DEPLOY.md).
  use ExUnit.Case, async: true

  @scripts Path.wildcard("deploy/do/*.sh")

  test "the deploy scripts exist and are executable" do
    names = Enum.map(@scripts, &Path.basename/1)
    assert Enum.sort(names) == ~w(bootstrap.sh deploy.sh git-push.sh provision.sh)

    for script <- @scripts do
      assert Bitwise.band(File.stat!(script).mode, 0o111) != 0, "#{script} is not executable"
    end
  end

  test "every script parses with bash -n" do
    for script <- @scripts do
      assert {_out, 0} = System.cmd("bash", ["-n", script], stderr_to_stdout: true)
    end
  end

  test "scripts are shellcheck clean when shellcheck is installed" do
    if System.find_executable("shellcheck") do
      assert {_out, 0} = System.cmd("shellcheck", @scripts, stderr_to_stdout: true)
    end
  end

  test "provision.sh sizes the stage as specified" do
    script = File.read!("deploy/do/provision.sh")
    assert script =~ "--size s-1vcpu-1gb"
    assert script =~ "--size db-s-1vcpu-1gb"
    assert script =~ "--storage-size-mib 10240"
    assert script =~ "CREATE EXTENSION IF NOT EXISTS citext"
    assert script =~ "CREATE EXTENSION IF NOT EXISTS postgis"
  end

  test "systemd units point at the droplet paths and carry no secrets" do
    app = File.read!("deploy/do/app.service")
    assert app =~ "EnvironmentFile=/etc/mc-emcomm/app.env"
    refute app =~ "postgresql.service"

    tunnel = File.read!("deploy/do/cloudflared-stage.service")
    assert tunnel =~ "EnvironmentFile=/etc/cloudflared/stage.env"
    assert tunnel =~ "cloudflared tunnel --no-autoupdate run"
  end

  test "the Sprite deployment scripts are gone" do
    refute File.exists?("deploy/sprite")
  end
end
