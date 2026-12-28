---
type: operations guide
title: CI and Deployment Guards
description: How the GitHub Actions CI workflow (test and dialyzer jobs), the repository lint that forbids any automatic deploy workflow (stage deploys are manual), the scheduled OpenWiki update workflow that commits regenerated docs and a static docs/ export straight to trunk through a Workload Identity Federation proxy for the Claude API and then asks GitHub Pages to rebuild, the precommit/prepush Mix aliases, the 90% coverage threshold and the opt-in git hooks fit together.
tags: [ci, github-actions, deployment, manual-deploy, dialyzer, coverage, git-hooks, credo, mix-aliases, openwiki, agents-md]
verified:
  - by: openwiki/0.11.0
    at: 2026-12-28T18:47:51.315Z
sources:
  - id: openwiki-source-6cad4b8eed1eda2e4658d2d0
    resource: repo://.credo.exs
  - id: openwiki-source-bf5be0c9253ed1d07b502e10
    resource: repo://.githooks/pre-commit
  - id: openwiki-source-baf30c604828cfde90a8ab63
    resource: repo://.githooks/pre-push
  - id: openwiki-source-bfd0db36686b3ba78468a4f2
    resource: repo://.github/scripts/anthropic-wif-proxy.mjs
  - id: openwiki-source-164e2da859b5277df81c7d94
    resource: repo://.github/workflows/ci.yml
  - id: openwiki-source-6d4b4e707b8d60b6ccfa3425
    resource: repo://.github/workflows/openwiki-update.yml
  - id: openwiki-source-ea70eb6c045047448e446296
    resource: repo://.gitignore
  - id: openwiki-source-8037e2358a2c4f9b2c722a11
    resource: repo://AGENTS.md
  - id: openwiki-source-a2371d6362e5db4bc834ad03
    resource: repo://CLAUDE.md
  - id: openwiki-source-f317ee207e1653d2033c81a4
    resource: repo://CONTRIBUTING.md
  - id: openwiki-source-1a6effb048d19cdd34576d31
    resource: repo://DEPLOY.md
  - id: openwiki-source-2a2101abb0d68047b8e73cb5
    resource: repo://deploy/do/deploy.sh
  - id: openwiki-source-fec038be5687f8d413b3fa2f
    resource: repo://deploy/do/git-push.sh
  - id: openwiki-source-72b5d686f860ea86c8592080
    resource: repo://mise.toml
  - id: openwiki-source-19fbc20699a8fb92055ed928
    resource: repo://mix.exs
  - id: openwiki-source-9085e1350fbb26fe4071bfd3
    resource: repo://test/deploy_scripts_test.exs
  - id: openwiki-source-92963c5f6983e09757957fff
    resource: repo://test/deploy_workflow_test.exs
  - id: openwiki-source-52ab31bc2ae057623128b58f
    resource: repo://test/project/pipeline_test.exs
  - id: openwiki-source-a874582e6e757f05b3f23152
    resource: repo://tools/openwiki/package-lock.json
  - id: openwiki-source-0431c65242fddae40dab270e
    resource: repo://tools/openwiki/package.json
generated: { by: "openwiki/0.11.0", at: "2026-12-28T18:47:51.315Z" }
---

# CI and Deployment Guards

The pipeline has these layers, plus an independent documentation workflow:

1. **`.github/workflows/ci.yml`**: the authoritative gate, with a `test` job and a `dialyzer` job.
2. **`mix precommit` / `mix prepush`** (defined in `mix.exs`): local mirrors of CI, wired to optional git hooks in `.githooks/`.
3. **No deploy workflow.** The former Fly.io `deploy.yml` was removed. Stage deploys to the DigitalOcean droplet are manual (an operator runs `deploy/do/git-push.sh`), `test/deploy_workflow_test.exs` fails CI if a deploy workflow gains an automatic trigger, and `test/deploy_scripts_test.exs` lints the `deploy/do` scripts and checks the code that keeps the Erlang cookie off the command line. See [Deployment and Configuration](deployment-and-configuration.md).
4. **`.github/workflows/openwiki-update.yml`**: a scheduled workflow (a `check` job gates an `update` job) that regenerates the `openwiki/` docs with the CLI pinned in `tools/openwiki` (through the `openwiki:update` and `openwiki:export` mise tasks), exports them as a static site into `docs/`, pushes both directly to `trunk` and requests a GitHub Pages rebuild. See [OpenWiki update workflow](#openwiki-update-workflow-openwiki-updateyml).

For runtime configuration and the stage host, see [Deployment and Configuration](deployment-and-configuration.md). For the test suite itself, see [Test Strategy](../testing/test-strategy.md). For a contributor-facing "what to run before a change" list, see [Change Checklist](../workflows/change-checklist.md).

```mermaid
flowchart LR
  Push[push to main/trunk or PR] --> CI[CI workflow]
  CI --> Test[test job]
  CI --> Dia[dialyzer job]
  Operator[operator runs git-push.sh] --> Hook[droplet post-receive hook]
  Hook --> DeploySh[deploy/do/deploy.sh]
```

CI and the stage deploy are not connected: a green CI run deploys nothing, and nothing checks that a pushed commit passed CI. The operator chooses what to push.

## CI workflow (`ci.yml`)

**Triggers and permissions.** CI runs on pushes to `main` or `trunk` and on every `pull_request`. The token is explicitly limited to `contents: read`, so the workflow stays least-privilege even in repositories whose default workflow permissions are write.

### `test` job

The job runs on `ubuntu-latest` with `MIX_ENV=test` and a PostgreSQL service container on port 5432, which the defaults in `config/test.exs` reach without a `DATABASE_URL`. The container is `postgis/postgis:18-3.7`, so geofence tests run against real PostGIS, not a mock. Toolchain is pinned through `erlef/setup-beam` (Elixir 1.20.5, OTP 29.2, matching `mise.toml`), and `deps` and `_build` are cached keyed on `mix.lock`.

Steps run in this order, and any failure fails the job:

| Step | What it guards |
| --- | --- |
| `mix deps.get` | Fetch dependencies |
| `mix audit` | Alias for `hex.audit` (retired packages) plus `deps.audit` (advisories); no advisory is acknowledged |
| `mix format --check-formatted` | Formatting |
| `mix deps.unlock --check-unused` | No stale entries in `mix.lock` |
| `mix compile --warnings-as-errors` | Zero compiler warnings |
| `mix credo --strict` | Static style/design analysis |
| `mix sobelow --config` | Phoenix security analysis; accepted findings live in `.sobelow-conf` |
| "Verify CLAUDE.md bridge" (`grep -qxF '@AGENTS.md' CLAUDE.md`) | `CLAUDE.md` contains a line that is exactly `@AGENTS.md` |
| `mix test --cover` | Test suite plus the coverage threshold |

### `dialyzer` job

A separate job runs in `MIX_ENV=dev`. It caches `deps`, `_build` and `priv/plts` keyed on `mix.lock`, then runs `mix dialyzer --format github` so findings appear as GitHub annotations. The PLT locations are set in the `dialyzer/0` function of `mix.exs`: `priv/plts/core.plt` and `priv/plts/project.plt`, with `:mix` and `:ex_unit` added to the PLT apps. Dialyzer is deliberately **not** part of `mix precommit`; it runs here and in `mix prepush`.

### Coverage threshold

`test_coverage/0` in `mix.exs` sets `summary: [threshold: 90]`, so `mix test --cover` exits non-zero under 90%. The percentage is meant to reflect product code, so `ignore_modules` excludes code the suite cannot exercise:

- `dev/` tooling (`Mix.Podman`, `Mix.Tasks.Podman.*`, `Mix.Tasks.Dev.Server`). These need a real podman.
- The release-time migrator `McEmcomm.Release`, which runs outside the SQL sandbox.
- Test scaffolding from `test/support` (cases, fixtures, helpers, `McEmcomm.StorageMock`, `McEmcomm.CallsignMock`).
- `McEmcomm.Storage.S3`, which makes real network calls. Tests stub `McEmcomm.Storage.Client` instead (see [Storage and Uploads](../architecture/storage-and-uploads.md)).
- `McEmcomm.Callsigns.HTTP`, for the same reason. Tests stub `McEmcomm.Callsigns.Client`.
- `McEmcomm.PostgrexTypes`, which is generated boilerplate.

If you add a module that tests cannot reach, add it to this list with a reason. Do not lower the threshold.

### Credo configuration

`.credo.exs` has a `default` config that covers `credo/`, `dev/`, `lib/`, `test/`, `priv/repo/migrations/` and similar directories, loads the project's own checks from `credo/*.ex` (see [Project Checks](../testing/project-checks.md)), and excludes `_build`, `deps` and `node_modules`. Its `strict: false` is only the default for local `mix credo`. CI, `precommit`, `prepush` and the pre-commit hook all pass `--strict`, which also surfaces low-priority issues. Notable settings: `Credo.Check.Design.TagTODO` has `exit_status: 2`, `MaxLineLength` is 120 at low priority, and `Design.AliasUsage` is disabled.

### Dependency advisory handling

The `audit` alias is plain `["hex.audit", "deps.audit"]`: no advisory is acknowledged for either. The last acknowledgement (gun, pulled in by the dev-only Sprites SDK) went away with that dependency; the earlier hackney and idna ones went when `ua_inspector` was dropped and Swoosh allowed the fixed idna. The comment on the alias says how to acknowledge one if it ever becomes necessary: add `--ignore-advisory-ids GHSA-...` to the `deps.audit` step with a reviewed justification.

## Local mirrors: aliases and hooks

`cli/0` in `mix.exs` sets `preferred_envs` so `precommit`, `prepush` and `prepush.ci` run in `:test`.

- **`mix precommit`** is the five-step fast subset: `format --check-formatted`, `deps.unlock --check-unused`, `compile --warnings-as-errors`, `credo --strict`, `test`.
- **`mix prepush.ci`** is the full CI mirror: `deps.get`, `audit`, format, unlock check, compile, credo, `sobelow --config`, the `@AGENTS.md` bridge check (a Mix function, `check_agents_md_bridge/1`, that raises when `CLAUDE.md` lacks the line), `test --cover`, and finally dialyzer.
- **`mix prepush`** is the entry point to use. It checks `ulimit -n` and, if the soft limit is below 10,240, re-runs `prepush.ci` via `sh -c "ulimit -n 10240; exec mix prepush.ci"`. macOS defaults to 256, and the combined run exhausts that with `:emfile`. The re-exec targets `prepush.ci`, not `prepush`, so a shell whose hard cap blocks the raise still runs once and does not recurse.
- Because the main run is in `:test`, the dialyzer step shells out with `MIX_ENV=dev` to match the CI job and its PLTs.

`test/project/pipeline_test.exs` keeps the two in step: a `mix` step in the CI `test` job that `prepush.ci` lacks fails the suite, as does a `precommit` step missing from `prepush.ci`. The same file compares the toolchain pins in `ci.yml`, `bootstrap.sh` and `deploy.sh` with `mise.toml`, and the PostGIS image in CI with the one `mix podman.up` runs.

### Git hooks

Hooks live in `.githooks/` and are opt-in. Enable them with `git config core.hooksPath .githooks` (also documented in `CONTRIBUTING.md`).

| Hook | Runs |
| --- | --- |
| `pre-commit` | `mix format --check-formatted` and `mix credo --strict` only (a faster subset than `precommit`, with no compile or tests) |
| `pre-push` | `mix prepush` (the full CI mirror) |

Both use `set -e`, so the first failing command aborts the commit or push.

## Deployment guard (`test/deploy_workflow_test.exs`)

There is no deploy workflow in `.github/workflows/`. The Fly.io deployment was removed and the stage runs on a DigitalOcean droplet that is deployed by hand with the `deploy-stage` skill (see [Agent Skills](../workflows/agent-skills.md)). `test/deploy_workflow_test.exs` is a repository lint rather than a unit test, run as part of `mix test`, with a single check:

- **No automatic deploys.** Any workflow whose file name matches `deploy*.yml` must not list `push`, `workflow_run`, or `schedule` as a trigger under its `on:` block. A future deploy workflow may therefore only be `workflow_dispatch` (manual). With no such file the test passes trivially.

The earlier checks for Fly tokens in workflow files were dropped together with the other Fly.io leftovers.

## Deploy script lint (`test/deploy_scripts_test.exs`)

A second repository lint covers the manual deployment itself. It asserts that `deploy/do/` holds exactly `bootstrap.sh`, `deploy.sh`, `git-push.sh` and `provision.sh`, all executable; that each parses with `bash -n`; that they are `shellcheck` clean when `shellcheck` is installed (skipped otherwise); that `provision.sh` still sizes the droplet `s-1vcpu-1gb`, the database `db-s-1vcpu-1gb` with 10240 MiB, and enables `citext` and `postgis`; and that the app unit reads `/etc/mc-emcomm/app.env` without depending on a local `postgresql.service` while the tunnel unit reads `/etc/cloudflared/stage.env` and runs `cloudflared tunnel --no-autoupdate run`.

### Erlang cookie and release start script

The generated `bin/mc_emcomm` would pass the Erlang cookie as a `--cookie` argument, where `ps` and `systemctl status` show it. The `cookie_from_home/1` release step in `mix.exs` therefore rewrites the script with `remove_cookie_argument/1` and deletes the then unused, world-readable `releases/COOKIE`. Erlang reads `/root/.erlang.cookie` instead, which `deploy/do/deploy.sh` creates with a random value when it is missing or empty. Three tests cover this:

- `remove_cookie_argument/1` drops the `RELEASE_COOKIE` assignment, its `export` and the `--cookie` argument from a sample start script, and leaves the other arguments alone.
- The same function raises `Mix.Error` when the script has nothing to remove or still mentions a cookie afterwards. A changed start script template thus fails `mix release` instead of exposing the cookie again.
- `deploy.sh` still contains the `/root/.erlang.cookie` path and `chmod 0400` on it, because Erlang refuses a cookie file that others can read.

The first two tests run the function on sample strings and the third only matches text in `deploy.sh`. No test builds a release or runs `deploy.sh`, so the `releases/COOKIE` deletion is not covered.

### Provisioning against stubs

The same file also **runs** `provision.sh`, with stub `doctl`, `aws` and `ssh` commands first on `PATH` that record every call, so nothing real is touched. Four cases pin what a rerun or a failure must do:

- an existing `NAME-fw` firewall is attached to the droplet and not created again;
- the short-lived full-access Spaces key is deleted when the bucket cannot be set up;
- the app's own Spaces key is deleted as well when the database cannot be prepared, because `app.env` was never written;
- on success the app's key is kept, and no secret appears in the output or in any command argument.

The lint covers `deploy/do/` only. The scripts inside `.claude/skills/` are not linted by a test.

## OpenWiki update workflow (`openwiki-update.yml`)

This workflow maintains the documentation and is independent of CI and of the stage deploy. It runs daily at 08:00 UTC and on `workflow_dispatch`, in the `openwiki-update` concurrency group, which never cancels a run in progress. Its token has `contents: write` (push to `trunk`), `pages: write` (request a Pages rebuild) and `id-token: write` (Workload Identity Federation with the Claude API). It has no pull-request permission and opens no pull request: generated docs go straight to `trunk` with no review gate.

### Pinned CLI and mise tasks

The OpenWiki CLI is pinned in one place that contributors and CI share, `tools/openwiki/`:

- [`tools/openwiki/package.json`](../../tools/openwiki/package.json) is a private, non-app package that pins exact versions of `openwiki` (0.11.0), `mermaid` (11.16.0) and `jsdom` (29.1.1), and allows the install script of `better-sqlite3@12.11.1`. `package-lock.json` beside it resolves `openwiki` to 0.11.0, and `/tools/openwiki/node_modules/` is git-ignored.
- [`mise.toml`](../../mise.toml) pins Node 24.24.0 only to run these tasks (the app has no Node toolchain) and defines three tasks:
  - `openwiki:install` runs `npm ci --no-audit --no-fund` in `tools/openwiki`.
  - `openwiki:update` depends on the install and runs `tools/openwiki/node_modules/.bin/openwiki code --update --print`. It needs a configured model provider.
  - `openwiki:export` depends on the install, runs `openwiki visualize openwiki --export docs`, touches `docs/.nojekyll` so Pages serves the files without a Jekyll build, and restores the committed `docs/graph.json` when only its `generatedAt` stamp differs, so quiet days produce no commit.
- The workflow runs these same tasks, so a local `mise run openwiki:update` and CI use the same CLI version.

To change the version, run `npm install --save-exact openwiki@X.Y.Z` in `tools/openwiki` and commit both `package.json` and the lockfile. A coding agent's own OpenWiki plugin is installed separately and should be pinned to the same version (see `CONTRIBUTING.md`, "OpenWiki").

### Jobs

**`check` job.** It checks out `trunk` with full history, reads `gitHead` from `openwiki/.last-update.json`, and sets `changed=true` if that commit is missing or not in the clone, or if `git diff --name-only <last> HEAD` outside `openwiki` and `docs` lists any file. Otherwise `changed=false` and the `update` job is skipped: no model call, export, push or Pages rebuild. This is needed because the workflow's own docs commits move `trunk`'s `HEAD` every day. A manual dispatch goes through the same check, so an error in the wiki prose alone does not trigger a regeneration.

**`update` job.** It needs `check` and runs only when `changed` is `'true'`. It sets `MISE_TASK_RUN_AUTO_INSTALL=false` so `mise run` does not install the Erlang toolchain. In order:

1. Checks out `trunk` with full history, so `openwiki code --update` can diff `HEAD` against the last documented commit; a shallow clone would hide it.
2. Installs only Node through `jdx/mise-action` (mise 2026.12.13, `install_args: node`), then runs `mise run openwiki:install` to install the pinned CLI.
3. Starts `.github/scripts/anthropic-wif-proxy.mjs` in the background on `127.0.0.1:8787`. OpenWiki accepts only a static API key, so it gets a placeholder, and the proxy replaces that with a short-lived federated bearer token on each request. The step polls for the ready file for up to 30 seconds. The proxy exchanges a token before it writes that file, so a misconfigured federation rule, or a proxy that exits early, fails this step.
4. Runs `mise run openwiki:update` as the `openwiki` step with `continue-on-error`, using `OPENWIKI_PROVIDER=anthropic`, the placeholder `ANTHROPIC_API_KEY`, `ANTHROPIC_BASE_URL=http://127.0.0.1:8787` and `OPENWIKI_MODEL_ID=claude-opus-5-6`.
5. Removes the transient `openwiki/.run.json` whenever the job was not cancelled.
6. If generation succeeded, runs `mise run openwiki:export`.
7. If generation succeeded, stages only `openwiki`, `docs` and `AGENTS.md` (plus `CLAUDE.md` when it exists, never workflow files). If nothing is staged it logs "No OpenWiki changes" and stops. Otherwise it commits `docs: update OpenWiki` as `github-actions[bot]` and runs `git push origin HEAD:trunk` without force, so a `trunk` that advanced during generation makes the run fail instead of being overwritten.
8. If generation succeeded, requests a GitHub Pages rebuild through the API when Pages is enabled, because a push made with `GITHUB_TOKEN` does not start one. This also runs when nothing was pushed.
9. A last step fails the job when the `openwiki` step outcome is `failure`.

Because the export, push and Pages steps require a successful `openwiki` outcome, a failed generation exports, commits, pushes and rebuilds nothing, while the state cleanup still runs.

## Operational notes and failure modes

- **Merged to trunk but stage did not change.** Expected: nothing deploys automatically. Push the commit to the droplet with `deploy/do/git-push.sh HOST` (see [Deployment and Configuration](deployment-and-configuration.md)).
- **The deploy push succeeded but stage still runs the old commit.** `git push` exits 0 even when the deploy failed, because the `post-receive` hook runs after the push was accepted. Compare `/healthz/version` with the pushed commit and read the push output for the error.
- **`McEmcomm.DeployWorkflowTest` fails.** A `deploy*.yml` workflow gained a `push`, `workflow_run` or `schedule` trigger. Remove it; deploys stay manual.
- **`mix release` fails with "the release start script handles the Erlang cookie in a new way".** The generated start script changed shape, for example after an Elixir upgrade. Update `remove_cookie_argument/1` in `mix.exs` and its sample script in `test/deploy_scripts_test.exs`. The test uses a fixed sample and CI builds no release, so this first appears when the droplet builds one.
- **CI passes locally but fails remotely.** The likely cause is that you ran only `precommit`, which skips audit, sobelow, the bridge check, coverage and dialyzer. (`pipeline_test.exs` keeps `prepush.ci` from drifting from `ci.yml`.)
- **CI-only failures after dependency changes.** Run `mix deps.unlock --unused` for lock cleanup, and read the message of `test/project/dependencies_test.exs` when a package or its license is refused.
- **OpenWiki run red or no docs commit.** If the proxy step fails, check that the four `ANTHROPIC_*` repository variables are set and match a federation rule in the Claude Console (there is no `ANTHROPIC_API_KEY` secret to check). A failed generation pushes nothing, so rerun the workflow. A rejected `git push` means `trunk` advanced during generation; rerun rather than force-push. "No OpenWiki changes" in the log is a normal success. If the `update` job shows as skipped, the `check` job found no changes outside `openwiki/` and `docs/` since the commit recorded in `openwiki/.last-update.json`; this is also normal. If the site looks stale after a green run, check that GitHub Pages is enabled (otherwise the rebuild step is skipped) and rerun, since the rebuild request is made even when nothing was pushed.
- **Local Postgres versus CI.** Local development (`postgis/postgis:18-3.7-alpine` under podman), CI (`18-3.7`) and the DigitalOcean stage cluster all run PostgreSQL 18; the local image is the Alpine variant of the same PostGIS release.
