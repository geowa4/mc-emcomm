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

  describe "the Erlang cookie" do
    test "is removed from the release start script's arguments" do
      script = """
      RELEASE_COOKIE="${RELEASE_COOKIE:-"$(cat "$RELEASE_ROOT/releases/COOKIE")"}"
      export RELEASE_COOKIE
      exec "$REL_VSN_DIR/elixir" \\
           --hidden --cookie "$RELEASE_COOKIE" \\
           --rpc-eval "$RELEASE_NODE" "$1"
      """

      assert McEmcomm.MixProject.remove_cookie_argument(script) == """
             exec "$REL_VSN_DIR/elixir" \\
                  --hidden \\
                  --rpc-eval "$RELEASE_NODE" "$1"
             """
    end

    test "fails the build when the start script changes shape" do
      for script <- ["exec elixir\n", ~s(exec elixir -setcookie "$RELEASE_COOKIE"\n)] do
        assert_raise Mix.Error, ~r/Erlang cookie/, fn ->
          McEmcomm.MixProject.remove_cookie_argument(script)
        end
      end
    end

    test "is created by deploy.sh for root only" do
      script = File.read!("deploy/do/deploy.sh")
      assert script =~ "COOKIE_FILE=/root/.erlang.cookie"
      assert script =~ ~s(chmod 0400 "$COOKIE_FILE")
    end
  end

  describe "provision.sh against stubbed doctl, aws, and ssh" do
    @describetag :tmp_dir

    test "attaches an existing firewall to the droplet", %{tmp_dir: dir} do
      {_out, 0, calls} = provision(dir, %{"FIREWALL" => "fw-1 stage-test-fw", "APP_ENV" => "yes"})

      assert calls =~ "doctl compute firewall add-droplets fw-1 --droplet-ids 42"
      refute calls =~ "firewall create"
    end

    test "deletes the full-access key when the bucket cannot be set up", %{tmp_dir: dir} do
      {_out, status, calls} = provision(dir, %{"AWS_STATUS" => "1"})

      assert status != 0
      assert calls =~ "doctl spaces keys create stage-test-admin"
      assert calls =~ "doctl spaces keys delete id-stage-test-admin"
      refute calls =~ "keys create stage-test-app"
    end

    test "deletes the app's key when the database cannot be prepared", %{tmp_dir: dir} do
      {_out, status, calls} = provision(dir, %{"PSQL_STATUS" => "1"})

      assert status != 0
      assert calls =~ "doctl spaces keys delete id-stage-test-admin"
      assert calls =~ "doctl spaces keys delete id-stage-test-app"
    end

    test "keeps the app's key, and no secret in an argument or the output", %{tmp_dir: dir} do
      {out, 0, calls} = provision(dir, %{})

      assert calls =~ "doctl spaces keys delete id-stage-test-admin"
      refute calls =~ "keys delete id-stage-test-app"
      refute out <> calls =~ "s3cret"
    end
  end

  # Runs the script with stubs first on PATH; returns its output, exit status,
  # and every stubbed command line.
  defp provision(dir, env) do
    log = Path.join(dir, "calls")

    for {name, body} <- [doctl: doctl_stub(), aws: "exit ${AWS_STATUS:-0}", ssh: ssh_stub()] do
      path = Path.join(dir, to_string(name))
      File.write!(path, "#!/usr/bin/env bash\necho \"#{name} $*\" >> \"$CALLS\"\n#{body}\n")
      File.chmod!(path, 0o755)
    end

    env =
      Map.merge(
        %{"PATH" => "#{dir}:#{System.get_env("PATH")}", "CALLS" => log, "SSH_KEY" => "1"},
        env
      )

    {out, status} =
      System.cmd(Path.expand("deploy/do/provision.sh"), ["stage-test"],
        env: env,
        stderr_to_stdout: true
      )

    {out, status, File.read!(log)}
  end

  defp doctl_stub do
    ~S"""
    case "$*" in
      "compute droplet list"*) echo "42 stage-test" ;;
      "compute droplet get"*) echo 192.0.2.1 ;;
      "compute firewall list"*) echo "${FIREWALL:-}" ;;
      "databases list"*) echo "db-1 stage-test-db" ;;
      "databases connection"*) echo '{"host":"db","port":1,"user":"doadmin","password":"s3cret"}' ;;
      "databases user get"*) echo '[{"password":"s3cret"}]' ;;
      "spaces keys create"*) echo "[{\"access_key\":\"id-$4\",\"secret_key\":\"s3cret\"}]" ;;
      "spaces keys list"*) echo "stage-test-admin id-stage-test-admin" ;;
    esac
    """
  end

  defp ssh_stub do
    ~S"""
    case "$*" in
      *" true") ;;
      *"echo yes || echo no"*) echo "${APP_ENV:-no}" ;;
      *psql*) cat > /dev/null; exit "${PSQL_STATUS:-0}" ;;
      *) cat > /dev/null ;;
    esac
    """
  end

  test "systemd units point at the droplet paths and carry no secrets" do
    app = File.read!("deploy/do/app.service")
    assert app =~ "EnvironmentFile=/etc/mc-emcomm/app.env"
    refute app =~ "postgresql.service"

    tunnel = File.read!("deploy/do/cloudflared-stage.service")
    assert tunnel =~ "EnvironmentFile=/etc/cloudflared/stage.env"
    assert tunnel =~ "cloudflared tunnel --no-autoupdate run"
  end
end
