---
type: operations guide
title: CI and Continuous Deployment
description: How the GitHub Actions CI workflow (test and dialyzer jobs), the Fly.io deploy workflow and its trigger guards, the scheduled OpenWiki update workflow that opens a docs pull request, the precommit/prepush Mix aliases, the 90% coverage threshold and the opt-in git hooks fit together.
tags: [ci, github-actions, deployment, fly-io, dialyzer, coverage, git-hooks, credo, mix-aliases, openwiki, agents-md]
verified:
  - by: openwiki/0.9.0
    at: 2026-11-29T21:28:57.497Z
sources:
  - id: openwiki-source-6cad4b8eed1eda2e4658d2d0
    resource: repo://.credo.exs
  - id: openwiki-source-bf5be0c9253ed1d07b502e10
    resource: repo://.githooks/pre-commit
  - id: openwiki-source-baf30c604828cfde90a8ab63
    resource: repo://.githooks/pre-push
  - id: openwiki-source-164e2da859b5277df81c7d94
    resource: repo://.github/workflows/ci.yml
  - id: openwiki-source-6766b7a0c14857435d2077c9
    resource: repo://.github/workflows/deploy.yml
  - id: openwiki-source-6d4b4e707b8d60b6ccfa3425
    resource: repo://.github/workflows/openwiki-update.yml
  - id: openwiki-source-8037e2358a2c4f9b2c722a11
    resource: repo://AGENTS.md
  - id: openwiki-source-a2371d6362e5db4bc834ad03
    resource: repo://CLAUDE.md
  - id: openwiki-source-19fbc20699a8fb92055ed928
    resource: repo://mix.exs
  - id: openwiki-source-92963c5f6983e09757957fff
    resource: repo://test/deploy_workflow_test.exs
generated: { by: "claude-code", at: "2026-11-29T21:28:57.497Z" }
---

# CI and Continuous Deployment

The pipeline has three layers that are intentionally kept in sync, plus an independent documentation workflow:

1. **`.github/workflows/ci.yml`**: the authoritative gate, with a `test` job and a `dialyzer` job.
2. **`mix precommit` / `mix prepush`** (defined in `mix.exs`): local mirrors of CI, wired to optional git hooks in `.githooks/`.
3. **`.github/workflows/deploy.yml`**: a Fly.io deploy that runs only after CI succeeds on the default branch (or by manual dispatch).
4. **`.github/workflows/openwiki-update.yml`**: a scheduled job that regenerates the `openwiki/` docs and proposes them as a pull request. It is not part of the CI-to-deploy chain. See [OpenWiki update workflow](#openwiki-update-workflow-openwiki-updateyml).

For runtime configuration and Fly specifics, see [Deployment and Configuration](deployment-and-configuration.md). For the test suite itself, see [Test Strategy](../testing/test-strategy.md). For a contributor-facing "what to run before a change" list, see [Change Checklist](../workflows/change-checklist.md).

```mermaid
flowchart LR
  Push[push to main/trunk or PR] --> CI[CI workflow]
  CI --> Test[test job]
  CI --> Dia[dialyzer job]
  CI -->|workflow_run completed| Deploy[Deploy workflow]
  Manual[workflow_dispatch] --> Deploy
  Deploy -->|guards pass| Fly[flyctl deploy --remote-only]
```

## CI workflow (`ci.yml`)

**Triggers and permissions.** CI runs on pushes to `main` or `trunk` and on every `pull_request`. The token is explicitly limited to `contents: read`, so the workflow stays least-privilege even in repositories whose default workflow permissions are write.

### `test` job

The job runs on `ubuntu-latest` with `MIX_ENV=test` and a `DATABASE_URL` pointing at a service container. The container is `postgis/postgis:17-3.5`, so geofence tests run against real PostGIS, not a mock. Toolchain is pinned through `erlef/setup-beam` (Elixir 1.20.3, OTP 28.3), and `deps` and `_build` are cached keyed on `mix.lock`.

Steps run in this order, and any failure fails the job:

| Step | What it guards |
| --- | --- |
| `mix deps.get` | Fetch dependencies |
| `mix audit` | Alias for `hex.audit` (retired packages) plus `deps.audit` (advisories), with reviewed advisory ids ignored |
| `mix format --check-formatted` | Formatting |
| `mix deps.unlock --check-unused` | No stale entries in `mix.lock` |
| `mix compile --warnings-as-errors` | Zero compiler warnings |
| `mix credo --strict` | Static style/design analysis |
| `mix sobelow --config` | Phoenix security analysis; accepted findings live in `.sobelow-conf` |
| bridge check (`grep -qxF '@AGENTS.md'` on `CLAUDE.md` and `GEMINI.md`) | Each agent-instruction file contains a line that is exactly `@AGENTS.md` |
| `mix usage_rules.sync --check` | Drift guard: fails if syncing would change the managed section of `AGENTS.md` |
| `mix test --cover` | Test suite plus the coverage threshold |

### `dialyzer` job

A separate job runs in `MIX_ENV=dev`. It caches `deps`, `_build` and `priv/plts` keyed on `mix.lock`, then runs `mix dialyzer --format github` so findings appear as GitHub annotations. The PLT locations are set in the `dialyzer/0` function of `mix.exs`: `priv/plts/core.plt` and `priv/plts/project.plt`, with `:mix` and `:ex_unit` added to the PLT apps. Dialyzer is deliberately **not** part of `mix precommit`; it runs here and in `mix prepush`.

### Coverage threshold

`test_coverage/0` in `mix.exs` sets `summary: [threshold: 90]`, so `mix test --cover` exits non-zero under 90%. The percentage is meant to reflect product code, so `ignore_modules` excludes code the suite cannot exercise:

- `dev/` tooling (`Mix.Sprite`, `Mix.Tasks.Sprite.*`, `Mix.Podman`, `Mix.Tasks.Podman.*`, `Mix.Tasks.Dev.Server`). These need a real sprite or podman.
- The release-time migrator `McEmcomm.Release`, which runs outside the SQL sandbox.
- Test scaffolding from `test/support` (cases, fixtures, helpers, `McEmcomm.StorageMock`).
- `McEmcomm.Storage.S3`, which makes real network calls. Tests stub `McEmcomm.Storage.Client` instead (see [Storage and Uploads](../architecture/storage-and-uploads.md)).
- `McEmcomm.PostgrexTypes`, which is generated boilerplate.

If you add a module that tests cannot reach, add it to this list with a reason. Do not lower the threshold.

### Credo configuration

`.credo.exs` has a `default` config that covers `dev/`, `lib/`, `test/` and similar directories and excludes `_build`, `deps` and `node_modules`. Its `strict: false` is only the default for local `mix credo`. CI, `precommit`, `prepush` and the pre-commit hook all pass `--strict`, which also surfaces low-priority issues. Notable settings: `Credo.Check.Design.TagTODO` has `exit_status: 2`, `MaxLineLength` is 120 at low priority, and `Design.AliasUsage` is disabled.

### Dependency advisory handling

Advisories acknowledged after review live in `acknowledged_advisory_ids/0` in `mix.exs` as GHSA ids, which the `audit` alias passes to `mix deps.audit --ignore-advisory-ids`. Nothing is acknowledged for `mix hex.audit`; the project no longer sets a `hex:` `ignore_advisories` list. The one entry is gun, which comes in through the dev-only Sprites SDK, and the in-file comment records why it has no exercised code path. The hackney and idna acknowledgements were removed when the `ua_inspector` dependency was dropped and Swoosh was updated to allow the fixed idna.

## Local mirrors: aliases and hooks

`cli/0` in `mix.exs` sets `preferred_envs` so `precommit`, `prepush` and `prepush.ci` run in `:test`.

- **`mix precommit`** is the five-step fast subset: `format --check-formatted`, `deps.unlock --check-unused`, `compile --warnings-as-errors`, `credo --strict`, `test`.
- **`mix prepush.ci`** is the full CI mirror: `deps.get`, `audit`, format, unlock check, compile, credo, `sobelow --config`, the `@AGENTS.md` bridge check (a Mix function that raises when `CLAUDE.md` or `GEMINI.md` lacks the line), `usage_rules.sync --check`, `test --cover`, and finally dialyzer.
- **`mix prepush`** is the entry point to use. It checks `ulimit -n` and, if the soft limit is below 10,240, re-runs `prepush.ci` via `sh -c "ulimit -n 10240; exec mix prepush.ci"`. macOS defaults to 256, and the combined run exhausts that with `:emfile`. The re-exec targets `prepush.ci`, not `prepush`, so a shell whose hard cap blocks the raise still runs once and does not recurse.
- Because the main run is in `:test`, the dialyzer step shells out with `MIX_ENV=dev` to match the CI job and its PLTs.

The comment on `prepush.ci` says to keep it in sync with `ci.yml`. Adding a CI step without adding it there makes local runs pass where CI fails.

### Git hooks

Hooks live in `.githooks/` and are opt-in. Enable them with `git config core.hooksPath .githooks` (also documented in `CONTRIBUTING.md`).

| Hook | Runs |
| --- | --- |
| `pre-commit` | `mix format --check-formatted` and `mix credo --strict` only (a faster subset than `precommit`, with no compile or tests) |
| `pre-push` | `mix prepush` (the full CI mirror) |

Both use `set -e`, so the first failing command aborts the commit or push.

## Deploy workflow (`deploy.yml`)

Continuous deployment to Fly.io is **inert until the repository is configured**. It needs a repository variable `FLY_APP` (the app name) and a secret `FLY_API_TOKEN` (a deploy token scoped to that app). The details are in `DEPLOY.md` under "Continuous deployment". The app name comes from the variable, not from `fly.toml`, so the rename task does not need to edit the workflow.

### Triggers

- `workflow_run` on workflow `CI` with type `completed`.
- `workflow_dispatch` for manual deploys.

### Guard condition on the `deploy` job

The job's `if:` requires `vars.FLY_APP != ''` and then one of:

- `workflow_dispatch` (any selected ref, bounded by the `production` environment's deployment branch policy), or
- a `workflow_run` where all four hold: the CI event was `push`, the head repository is this repository, the conclusion was `success`, and `head_branch` equals the repository default branch.

The comments explain the reasoning. `workflow_run` runs with this repository's secrets whatever triggered CI, and a fork's pull request reports the fork's branch name, which could be anything. So `head_branch` alone is insufficient. Requiring a push event from the same repository rules forks out. A CI run for a pull request therefore never deploys.

### Execution

1. The job runs in the `production` environment with URL `https://<FLY_APP>.fly.dev`. `FLY_APP` and `FLY_API_TOKEN` are exposed as env vars.
2. The `Require FLY_API_TOKEN` step fails fast with an error annotation if `FLY_APP` is set but the token is missing.
3. `actions/checkout` uses `ref: ${{ github.event.workflow_run.head_sha || github.sha }}`. `workflow_run` would otherwise check out the default branch, and this makes it deploy the exact commit CI verified.
4. flyctl is installed via `superfly/flyctl-actions/setup-flyctl`, pinned to a commit SHA rather than a tag.
5. `flyctl deploy --remote-only --app "$FLY_APP" --build-arg GIT_SHA="$(git rev-parse HEAD)"` builds on Fly's remote builder and passes the commit SHA into the image build.

### Concurrency and permissions

`concurrency.group: fly-deploy` with `cancel-in-progress: false` serializes deploys. A queued deploy waits instead of cancelling the running one, because interrupting a blue-green rollout leaves both colours up. The workflow token has `contents: read` only. Deploy authority comes from `FLY_API_TOKEN`.

### Rename-safety test

`test/deploy_workflow_test.exs` is a repository lint rather than a unit test. It reads `.github/workflows/deploy.yml` and refutes that it contains any rename placeholder (`McEmcommWeb`, `McEmcomm`, `mc_emcomm`, `mc-emcomm`). The reason is that `mix mc_emcomm.rename` would silently leave a hard-coded placeholder behind. If you need an app-specific value in the deploy workflow, take it from a repository variable or secret, as with `FLY_APP`. Note that comments count, because the test scans the whole file contents.

## OpenWiki update workflow (`openwiki-update.yml`)

This workflow keeps the generated `openwiki/` wiki current without a human running the CLI. It is independent of `ci.yml` and `deploy.yml`: it does not trigger on pushes, and it never deploys.

**Triggers and permissions.** It runs on `workflow_dispatch` and on a daily cron (`0 8 * * *`). Unlike the other workflows, the token has `contents: write` and `pull-requests: write`, because it pushes a branch and opens a pull request, and `id-token: write`, so the job can request a GitHub OIDC token for Workload Identity Federation with the Claude API.

**Steps, in order:**

1. `actions/checkout` with `fetch-depth: 0`. The full history is required so `openwiki code --update` can diff `HEAD` against the commit it last documented. A shallow clone hides that commit and the update would run against an empty change summary.
2. Node.js 22, then a global `npm install` of pinned `openwiki@0.9.0` plus optional `mermaid` and `jsdom`, which add high-fidelity validation of Mermaid diagrams.
3. A federation proxy (`.github/scripts/anthropic-wif-proxy.mjs`) is started in the background and the step waits up to 30 seconds for its ready file, failing the job if the token exchange fails. OpenWiki only accepts a static `ANTHROPIC_API_KEY`, so the proxy swaps a placeholder key for a federated bearer token and refreshes it during the run. No Anthropic API key is stored as a secret.
4. `openwiki code --update --print` (step id `openwiki`, `continue-on-error: true`). It is configured for the Anthropic provider with the placeholder key and `ANTHROPIC_BASE_URL` pointing at the local proxy, and `OPENWIKI_LANGSMITH_API_KEY` for the LangSmith connector. Optional LangSmith tracing of the run itself uses `LANGSMITH_API_KEY`.
5. `rm -f -- openwiki/.run.json` removes transient run state so it never lands in the PR. It runs under `!cancelled()`, so it also runs after a failed generation.
6. A path-listing step builds the staging list `openwiki,AGENTS.md,.github/workflows/openwiki-update.yml`, appending `CLAUDE.md` only if that file exists, because `git add` on a missing path fails and then stages nothing.
7. `peter-evans/create-pull-request` stages only those `add-paths` on the fixed branch `openwiki/update`, titled `docs: update OpenWiki`. Reusing one branch means a still-open PR is refreshed rather than duplicated. Nothing else in the working tree is committed.
8. If a PR URL was produced, a notice annotation links to it.
9. A final step runs `exit 1` when the `openwiki` step's outcome was `failure`.

**Failure semantics.** Because generation is `continue-on-error`, a failed run still opens a PR that preserves only the pages completed before the failure, and the PR body records the OpenWiki outcome. Merging it makes that progress the baseline for the next scheduled run. The job itself is then marked failed so the problem remains visible. Third-party actions are pinned to commit SHAs.

### Interaction with `AGENTS.md`

`AGENTS.md` is both an input to CI and an output of this workflow, so the two must not conflict:

- OpenWiki maintains its own block in `AGENTS.md`, delimited by `<!-- OPENWIKI:START -->` and `<!-- OPENWIKI:END -->`. It tells agents to treat `openwiki/` as optional just-in-time context and not to hand-edit generated pages. This block sits after the `<!-- usage-rules-end -->` marker, outside the managed section that `usage_rules` maintains, so the two writers own separate regions of the same file.
- The `mix usage_rules.sync --check` drift guard in `ci.yml` (and in `prepush.ci`) compares the usage_rules-managed section as configured by `usage_rules/0` in `mix.exs`. It targets `AGENTS.md` with `usage_rules:all`, `phoenix:all` and `~r/^phoenix_/`. After a dependency change, run `mix usage_rules.sync` and commit the result; do not edit inside the managed markers by hand.
- The bridge check requires `CLAUDE.md` and `GEMINI.md` to each contain a line that is exactly `@AGENTS.md`. `CLAUDE.md` currently consists of just that line, which is why the update workflow stages `CLAUDE.md` when present (an OpenWiki run may touch it) and why a PR that rewrites it must keep the bridge line.
- The `openwiki-update.yml` file itself is in the staged list, so changes OpenWiki makes to the workflow ride in the same PR.

Pull requests trigger `ci.yml`, so a bot PR touching `AGENTS.md` is subject to the same bridge and drift checks as any other change. Merging the PR is the only way generated docs reach the default branch.

## Operational notes and failure modes

- **Deploy did not start.** Check, in order: `FLY_APP` is unset, CI was triggered by a pull request or a fork, CI concluded with something other than `success`, or the branch is not the default branch. Each makes the job skip silently, not fail.
- **Deploy fails immediately with a missing-token error.** `FLY_APP` is set but the `FLY_API_TOKEN` secret is not.
- **CI passes locally but fails remotely.** The likely causes are that `prepush.ci` has drifted from `ci.yml`, or that you ran only `precommit`, which skips audit, sobelow, usage_rules, coverage and dialyzer.
- **CI-only failures after dependency changes.** Run `mix usage_rules.sync` and commit the result, and `mix deps.unlock --unused` for lock cleanup.
- **OpenWiki PR missing or run red.** Check that the `ANTHROPIC_API_KEY` secret is set and that the run used full history. A red run with a PR means partial progress was preserved. Merge the PR before the next scheduled run so it becomes the baseline.
- **Local Postgres versus CI.** `SPEC.md` notes that local dev pins a different PostGIS minor version (`17-3.6-alpine`) from CI's `17-3.5`. The same PostgreSQL major is a deliberate tolerance.
