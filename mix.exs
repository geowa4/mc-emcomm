defmodule McEmcomm.MixProject do
  use Mix.Project

  def project do
    [
      app: :mc_emcomm,
      version: "0.1.0",
      elixir: "~> 1.20",
      elixirc_paths: elixirc_paths(Mix.env()),
      test_coverage: test_coverage(),
      start_permanent: Mix.env() == :prod,
      aliases: aliases(),
      deps: deps(),
      compilers: [:phoenix_live_view] ++ Mix.compilers(),
      listeners: [Phoenix.CodeReloader],
      releases: releases(),
      dialyzer: dialyzer()
    ]
  end

  # Configuration for the OTP application.
  #
  # Type `mix help compile.app` for more information.
  def application do
    [
      mod: {McEmcomm.Application, []},
      extra_applications: [:logger, :runtime_tools, :os_mon]
    ]
  end

  def cli do
    [
      preferred_envs: [precommit: :test, prepush: :test, "prepush.ci": :test]
    ]
  end

  # Specifies which paths to compile per environment. `dev/` holds developer
  # tooling (the `mix podman.*` tasks) that is never compiled into a release.
  defp elixirc_paths(:test), do: ["lib", "dev", "test/support"]
  defp elixirc_paths(:dev), do: ["lib", "dev"]
  defp elixirc_paths(_), do: ["lib"]

  # Coverage is enforced by CI (`mix test --cover`). Code that the suite cannot
  # exercise is excluded so the percentage reflects product code only.
  defp test_coverage do
    [
      summary: [threshold: 90],
      ignore_modules: [
        # dev/ tooling: exercised only against a real podman (CONTRIBUTING.md § Setup).
        Mix.Podman,
        ~r/^Mix\.Tasks\.Podman\./,
        Mix.Tasks.Dev.Server,
        # Release-time migrator; runs outside the SQL sandbox.
        McEmcomm.Release,
        # Test scaffolding compiled from test/support.
        McEmcomm.DataCase,
        McEmcommWeb.ConnCase,
        McEmcomm.AccountsFixtures,
        McEmcomm.ResendHelpers,
        McEmcommWeb.FailingBodyAdapter,
        McEmcomm.McEmcommFixtures,
        McEmcomm.CallsignFixtures,
        McEmcomm.OAuthFixtures,
        McEmcommWeb.MCPHelpers,
        McEmcomm.StorageMock,
        McEmcomm.CallsignMock,
        # Real network calls; tests stub McEmcomm.Callsigns.Client instead (§34).
        McEmcomm.Callsigns.HTTP,
        # Real ReqS3/network calls — tests stub McEmcomm.Storage.Client via
        # McEmcomm.StorageMock instead (§18); this module is never exercised.
        McEmcomm.Storage.S3,
        # `Postgrex.Types.define/3`-generated boilerplate, no logic of its own.
        McEmcomm.PostgrexTypes
      ]
    ]
  end

  # Specifies your project dependencies.
  #
  # Type `mix help deps` for examples and options.
  defp deps do
    [
      # Phoenix / web
      {:phoenix, "~> 1.8.11"},
      {:phoenix_ecto, "~> 4.5"},
      {:ecto_sql, "~> 3.13"},
      {:postgrex, "~> 0.20"},
      {:phoenix_html, "~> 4.1"},
      {:phoenix_live_reload, "~> 1.2", only: :dev},
      {:phoenix_live_view, "~> 1.2.9"},
      {:lazy_html, ">= 0.1.0", only: :test},
      {:phoenix_live_dashboard, "~> 0.8.3"},
      {:ecto_psql_extras, "~> 0.8"},
      {:bandit, "~> 1.0"},
      {:dns_cluster, "~> 0.2.0"},
      {:gettext, "~> 1.0"},
      {:jason, "~> 1.2"},

      # Geo / PostGIS
      {:geo, "~> 4.1"},
      {:geo_postgis, "~> 3.7"},

      # GPX route files (McEmcomm.Gpx is the only caller)
      {:saxy, "~> 1.7"},

      # APRS-IS packet parsing (McEmcomm.Aprs.Packet is the only caller)
      {:aprs, "~> 2.1"},

      # Assets, sightings, uploads
      {:eqrcode, "~> 0.2.1"},
      {:req_s3, "~> 0.2"},
      {:ecto_network, "~> 1.6"},

      # Assets (no Node)
      {:esbuild, "~> 0.10", runtime: Mix.env() == :dev},
      {:tailwind, "~> 0.5", runtime: Mix.env() == :dev},
      {:heroicons,
       github: "tailwindlabs/heroicons",
       tag: "v2.2.0",
       sparse: "optimized",
       app: false,
       compile: false,
       depth: 1},
      {:daisyui,
       github: "saadeghi/daisyui",
       tag: "v5.5.20",
       sparse: "packages/bundle",
       app: false,
       compile: false,
       depth: 1},

      # Auth
      {:argon2_elixir, "~> 4.0"},
      {:nimble_totp, "~> 1.0"},

      # Email + HTTP
      {:swoosh, "~> 1.20"},
      {:req, "~> 0.5"},
      # Client ID metadata documents (McEmcomm.OAuth.ClientMetadata.HTTP is the
      # only caller), where Req's pool per host would not do.
      {:mint, "~> 1.8"},

      # Observability
      {:telemetry_metrics, "~> 1.0"},
      {:telemetry_poller, "~> 1.0"},
      {:prom_ex, "~> 1.12.0"},
      # The exporter is listed before the SDK and marked :permanent in releases/0
      # so that it outlives the SDK on shutdown.
      {:opentelemetry_exporter, "~> 1.10"},
      {:opentelemetry, "~> 1.7"},
      {:opentelemetry_api, "~> 1.5"},
      {:opentelemetry_phoenix, "~> 2.0"},
      {:opentelemetry_bandit, "~> 0.3.0"},
      {:opentelemetry_ecto, "~> 1.2"},
      {:logger_json, "~> 7.0"},

      # Dev / test tooling
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      # Security scanning, both run in CI: mix_audit checks the lock against
      # the advisory database (`mix hex.audit` only reports retired packages),
      # sobelow is Phoenix-specific static analysis (see .sobelow-conf).
      {:mix_audit, "~> 2.1", only: [:dev, :test], runtime: false},
      {:sobelow, "~> 0.15", only: [:dev, :test], runtime: false},
      {:tidewave, "~> 0.9", only: :dev},
      {:phoenix_test, "~> 0.12.1", only: :test, runtime: false},
      {:mox, "~> 1.2", only: :test},
      {:stream_data, "~> 1.0", only: [:dev, :test]}
    ]
  end

  # Aliases are shortcuts or tasks specific to the current project.
  # For example, to install project dependencies and perform other setup tasks, run:
  #
  #     $ mix setup
  #
  # See the documentation for `Mix` for more info on aliases.
  defp aliases do
    [
      setup: ["deps.get", "ecto.setup", "assets.setup", "assets.build"],
      "ecto.setup": ["ecto.create", "ecto.migrate", "run priv/repo/seeds.exs"],
      "ecto.reset": ["ecto.drop", "ecto.setup"],
      test: ["ecto.create --quiet", "ecto.migrate --quiet", "test"],
      "assets.setup": ["tailwind.install --if-missing", "esbuild.install --if-missing"],
      "assets.build": ["tailwind mc_emcomm", "esbuild mc_emcomm"],
      "assets.deploy": [
        "tailwind mc_emcomm --minify",
        "esbuild mc_emcomm --minify",
        "phx.digest"
      ],
      # Both dependency audits in one step. No advisories are acknowledged;
      # if one must be, add `--ignore-advisory-ids GHSA-...` with a reviewed
      # justification here.
      audit: ["hex.audit", "deps.audit"],
      precommit: [
        "format --check-formatted",
        "deps.unlock --check-unused",
        "compile --warnings-as-errors",
        "credo --strict",
        "test"
      ],
      # Full CI mirror — run `mix prepush`, not prepush.ci. The steps live in
      # `prepush.ci`; this entry point re-execs them under a raised open-files
      # limit when the shell's is low (macOS defaults to 256, and the combined
      # run exhausts that with :emfile).
      prepush: [&prepush/1],
      # Everything `precommit` runs plus the CI-only steps
      # (.github/workflows/ci.yml) — dependency audits, sobelow, the bridge
      # check, coverage, and dialyzer (in :dev, matching the CI job). Wired to
      # `git push` via .githooks/pre-push. test/project/pipeline_test.exs
      # keeps it in sync with the workflow.
      "prepush.ci": [
        "deps.get",
        "audit",
        "format --check-formatted",
        "deps.unlock --check-unused",
        "compile --warnings-as-errors",
        "credo --strict",
        "sobelow --config",
        &check_agents_md_bridge/1,
        "test --cover",
        &dialyzer_dev/1
      ]
    ]
  end

  # The whole prepush.ci run shares one BEAM, and its accumulated descriptors
  # overflow macOS's default 256 soft limit partway through. The limit can't be
  # raised from inside the VM, so when it's low, rerun prepush.ci in a shell
  # that raises it first (exec into prepush.ci, not prepush, so a shell whose
  # hard cap blocks the raise still runs once instead of recursing).
  @fd_soft_limit 10_240

  defp prepush(_args) do
    if fd_soft_limit_adequate?() do
      Mix.Task.run("prepush.ci")
    else
      shell_cmd = "ulimit -n #{@fd_soft_limit} 2>/dev/null; exec mix prepush.ci"

      case Mix.shell().cmd(shell_cmd) do
        0 -> :ok
        status -> exit({:shutdown, status})
      end
    end
  end

  # `ulimit` is a shell builtin and the child inherits our limit, so this
  # reports the limit `prepush.ci` would run under.
  defp fd_soft_limit_adequate? do
    case ~c"ulimit -n" |> :os.cmd() |> to_string() |> String.trim() do
      "unlimited" -> true
      limit -> String.to_integer(limit) >= @fd_soft_limit
    end
  end

  # CI's "Verify CLAUDE.md bridge" step: the file must contain a line that is
  # exactly `@AGENTS.md` so agents loading it pull in AGENTS.md.
  defp check_agents_md_bridge(_args) do
    if "@AGENTS.md" not in String.split(File.read!("CLAUDE.md"), "\n") do
      Mix.raise("CLAUDE.md is missing the `@AGENTS.md` bridge line")
    end
  end

  # The dialyzer CI job runs in :dev (PLTs under priv/plts); a sub-shell keeps
  # that env while the rest of `prepush.ci` runs in :test.
  defp dialyzer_dev(_args) do
    Mix.shell().info("==> mix dialyzer (MIX_ENV=dev)")

    case Mix.shell().cmd("mix dialyzer", env: [{"MIX_ENV", "dev"}]) do
      0 -> :ok
      status -> Mix.raise("mix dialyzer exited with status #{status}")
    end
  end

  # Release configuration. The OpenTelemetry exporter must be :permanent and
  # start before the (:temporary) SDK so that it outlives the SDK on shutdown.
  defp releases do
    [
      mc_emcomm: [
        applications: [
          opentelemetry_exporter: :permanent,
          opentelemetry: :temporary
        ],
        steps: [:assemble, &cookie_from_home/1]
      ]
    ]
  end

  # The generated bin/mc_emcomm passes the Erlang cookie as an argument, where
  # `ps` and `systemctl status` show it. Without the argument, Erlang reads
  # ~/.erlang.cookie, which deploy/do/deploy.sh creates. The world-readable
  # releases/COOKIE is then unused, so it is deleted.
  defp cookie_from_home(release) do
    script = Path.join([release.path, "bin", to_string(release.name)])
    File.write!(script, script |> File.read!() |> remove_cookie_argument())
    File.rm!(Path.join([release.path, "releases", "COOKIE"]))
    release
  end

  @doc false
  def remove_cookie_argument(script) do
    stripped =
      script
      |> String.replace(~r/^(RELEASE_COOKIE=.*|export RELEASE_COOKIE)\n/m, "")
      |> String.replace(~s( --cookie "$RELEASE_COOKIE"), "")

    if stripped == script or stripped =~ ~r/cookie/i do
      Mix.raise(
        "the release start script handles the Erlang cookie in a new way; " <>
          "update remove_cookie_argument/1 in mix.exs so that it stays off the command line"
      )
    end

    stripped
  end

  # Dialyzer runs as a dedicated CI job and in `mix prepush` (not in
  # `mix precommit`). The PLTs live under priv/plts so CI can cache them keyed
  # on mix.lock.
  defp dialyzer do
    [
      plt_core_path: "priv/plts/core.plt",
      plt_local_path: "priv/plts/project.plt",
      plt_add_apps: [:mix, :ex_unit]
    ]
  end
end
