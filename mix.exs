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
      dialyzer: dialyzer(),
      usage_rules: usage_rules(),
      hex: hex()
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
  # tooling (the `mix sprite.*` tasks) whose dependencies are dev-only, so it
  # is never compiled into a release.
  defp elixirc_paths(:test), do: ["lib", "dev", "test/support"]
  defp elixirc_paths(:dev), do: ["lib", "dev"]
  defp elixirc_paths(_), do: ["lib"]

  # Coverage is enforced by CI (`mix test --cover`). Code that the suite cannot
  # exercise is excluded so the percentage reflects product code only.
  defp test_coverage do
    [
      summary: [threshold: 90],
      ignore_modules: [
        # dev/ tooling: exercised only against a real sprite (CONTRIBUTING.md § Sprites).
        Mix.Sprite,
        ~r/^Mix\.Tasks\.Sprite\./,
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
        McEmcomm.OAuthFixtures,
        McEmcommWeb.MCPHelpers,
        McEmcomm.StorageMock,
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

      # APRS-IS packet parsing (McEmcomm.Aprs.Packet is the only caller)
      {:aprs, "~> 1.0"},

      # Assets, sightings, uploads
      {:eqrcode, "~> 0.2.1"},
      {:ua_inspector, "~> 3.12"},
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
      {:igniter, "~> 0.8", only: [:dev, :test]},
      {:usage_rules, "~> 1.2", only: [:dev, :test]},
      {:tidewave, "~> 0.9", only: :dev},
      {:sprites, "~> 0.2.1", only: [:dev, :test]},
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
      # Both dependency audits in one step. They cover different ground —
      # hex.audit reports retired packages, deps.audit reports advisories —
      # and each identifies an acknowledged advisory its own way; see
      # acknowledged_advisory_ids/0.
      audit: [
        "hex.audit",
        "deps.audit --ignore-advisory-ids #{Enum.join(acknowledged_advisory_ids(), ",")}"
      ],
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
      # (.github/workflows/ci.yml) — dependency audits, sobelow, the two drift
      # guards, coverage, and dialyzer (in :dev, matching the CI job). Wired to
      # `git push` via .githooks/pre-push. Keep in sync with the workflow.
      "prepush.ci": [
        "deps.get",
        "audit",
        "format --check-formatted",
        "deps.unlock --check-unused",
        "compile --warnings-as-errors",
        "credo --strict",
        "sobelow --config",
        &check_agents_md_bridges/1,
        "usage_rules.sync --check",
        &ensure_ua_inspector_databases/1,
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

  # CI's "Verify CLAUDE.md and GEMINI.md bridges" step: each file must contain
  # a line that is exactly `@AGENTS.md` so agents loading it pull in AGENTS.md.
  defp check_agents_md_bridges(_args) do
    for file <- ["CLAUDE.md", "GEMINI.md"],
        "@AGENTS.md" not in String.split(File.read!(file), "\n") do
      Mix.raise("#{file} is missing the `@AGENTS.md` bridge line")
    end
  end

  # CI downloads the ua_inspector parser databases only when the build cache
  # lacks them; do the same here before the test run needs them.
  defp ensure_ua_inspector_databases(_args) do
    pattern = Path.join(Mix.Project.build_path(), "lib/ua_inspector/priv/*.yml")

    if Path.wildcard(pattern) == [] do
      Mix.Task.run("ua_inspector.download", ["--force", "--quiet"])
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
        ]
      ]
    ]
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

  # Advisories acknowledged after review (`mix hex.audit` runs in CI). Remove
  # each entry once the fix is released and the dependency updated.
  defp hex do
    [
      # gun comes in through the dev-only Sprites SDK, which uses it purely as
      # an HTTP/WebSocket client against api.sprites.dev with fixed headers.
      # The advisory is a response-splitting issue that requires
      # attacker-controlled header values, which the `mix sprite.*` tasks
      # never send. Affected: gun 2.8.0 (latest as of 2026-11).
      #
      # hackney comes in solely through ua_inspector, which uses it only in
      # the offline `mix ua_inspector.download` task (fetching its parser
      # database from a fixed GitHub URL, not part of request handling).
      # McEmcomm calls UAInspector.parse/2 when recording a sighting, but
      # parsing reads only the ETS-loaded databases and never touches
      # hackney, so its CRLF-injection/SSRF/TLS-timeout advisories have no
      # exercised code path here. The pinned-CA advisory (CVE-2026-115693)
      # needs custom `cacerts`/`cacertfile` options, which nothing here sets,
      # and the idna one (CVE-2026-117678, hackney's IDNA dependency) needs
      # attacker-supplied punycode hostnames, which that task never sees.
      # ua_inspector pins hackney ~> 1.0, so no fixed release is reachable.
      # Affected: hackney 1.25.0, idna 6.1.1 (as of 2026-11).
      ignore_advisories: [
        "CVE-2026-47069",
        "CVE-2026-47071",
        "CVE-2026-47075",
        "CVE-2026-47076",
        "CVE-2026-115693",
        "CVE-2026-117678"
      ]
    ]
  end

  # The GHSA counterparts of the CVEs `hex/0` acknowledges, for `mix deps.audit`
  # (`mix hex.audit` matches advisories by CVE, mix_audit by GHSA id, so the
  # same reviewed set has to be spelled both ways).
  defp acknowledged_advisory_ids do
    ~w(
      GHSA-w4f7-4cxr-rv3c
      GHSA-gp9c-pm5m-5cxr
      GHSA-j9wq-vxxc-94wf
      GHSA-mp55-p8c9-rfw2
      GHSA-pj7v-xfvx-wmjq
      EEF-CVE-2026-115693
      EEF-CVE-2026-117678
    )
  end

  # usage_rules keeps the dependency usage rules in AGENTS.md's managed section
  # in sync with the installed versions. Run `mix usage_rules.sync` after every
  # dependency change and commit the result; CI fails on drift.
  defp usage_rules do
    [
      file: "AGENTS.md",
      usage_rules: [
        # usage_rules' own rules plus its built-in Elixir and OTP sub-rules.
        "usage_rules:all",
        # Phoenix ships its Phoenix.new-derived guidance as sub-rules
        # (elixir, html, ecto, liveview, phoenix); phoenix_* packages that
        # publish rules are picked up by the regex.
        "phoenix:all",
        ~r/^phoenix_/
      ]
    ]
  end
end
