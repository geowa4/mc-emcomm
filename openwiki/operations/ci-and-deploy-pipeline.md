---
type: operations guide
title: CI and Continuous Deployment
description: How the GitHub Actions CI workflow (test and dialyzer jobs), the Fly.io deploy workflow and its trigger guards, the scheduled OpenWiki update workflow that commits regenerated docs and a static docs/ export straight to trunk through a Workload Identity Federation proxy for the Claude API and then asks GitHub Pages to rebuild, the precommit/prepush Mix aliases, the 90% coverage threshold and the opt-in git hooks fit together.
tags: [ci, github-actions, deployment, fly-io, dialyzer, coverage, git-hooks, credo, mix-aliases, openwiki, agents-md]
verified:
  - by: openwiki/0.9.0
    at: 2026-12-20T14:12:00.793Z
sources:
  - id: openwiki-source-6cad4b8eed1eda2e4658d2d0
    resource: repo://.credo.exs
  - id: openwiki-source-715dace563ef484b6e8bd1e2
    resource: repo://.dockerignore
  - id: openwiki-source-bf5be0c9253ed1d07b502e10
    resource: repo://.githooks/pre-commit
  - id: openwiki-source-baf30c604828cfde90a8ab63
    resource: repo://.githooks/pre-push
  - id: openwiki-source-bfd0db36686b3ba78468a4f2
    resource: repo://.github/scripts/anthropic-wif-proxy.mjs
  - id: openwiki-source-164e2da859b5277df81c7d94
    resource: repo://.github/workflows/ci.yml
  - id: openwiki-source-6766b7a0c14857435d2077c9
    resource: repo://.github/workflows/deploy.yml
  - id: openwiki-source-6d4b4e707b8d60b6ccfa3425
    resource: repo://.github/workflows/openwiki-update.yml
  - id: openwiki-source-e119253b3c3737247dc63f2a
    resource: repo://.openwikiignore
  - id: openwiki-source-8037e2358a2c4f9b2c722a11
    resource: repo://AGENTS.md
  - id: openwiki-source-a2371d6362e5db4bc834ad03
    resource: repo://CLAUDE.md
  - id: openwiki-source-bb1ebe868e35e9e500714501
    resource: repo://Dockerfile
  - id: openwiki-source-19fbc20699a8fb92055ed928
    resource: repo://mix.exs
  - id: openwiki-source-92963c5f6983e09757957fff
    resource: repo://test/deploy_workflow_test.exs
generated: { by: "openwiki/0.9.0", at: "2026-12-20T14:12:00.793Z" }
---

# CI and Continuous Deployment

The pipeline has three layers that are intentionally kept in sync, plus an independent documentation workflow:

1. **`.github/workflows/ci.yml`**: the authoritative gate, with a `test` job and a `dialyzer` job.
2. **`mix precommit` / `mix prepush`** (defined in `mix.exs`): local mirrors of CI, wired to optional git hooks in `.githooks/`.
3. **`.github/workflows/deploy.yml`**: a Fly.io deploy that runs only after CI succeeds on the default branch (or by manual dispatch).
4. **`.github/workflows/openwiki-update.yml`**: a scheduled workflow (a `check` job gates an `update` job) that regenerates the `openwiki/` docs, exports them as a static site into `docs/`, pushes both directly to `trunk` and requests a GitHub Pages rebuild. It is not part of the CI-to-deploy chain. See [OpenWiki update workflow](#openwiki-update-workflow-openwiki-updateyml).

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
5. `flyctl deploy --remote-only --app "$FLY_APP" --build-arg GIT_SHA="$(git rev-parse HEAD)"` builds on Fly's remote builder and passes the commit SHA into the image build. The `Dockerfile` declares `ARG GIT_SHA=unknown` in its final stage and bakes it into `ENV GIT_SHA`, so the version stays correct across rollbacks; the app exposes it at `/healthz/version` and as the OpenTelemetry `service.version`. The image is a two-stage build (a `hexpm/elixir` builder that runs `mix release`, then a slim Debian runner that runs `/app/bin/server` as `nobody`).

### Concurrency and permissions

`concurrency.group: fly-deploy` with `cancel-in-progress: false` serializes deploys. A queued deploy waits instead of cancelling the running one, because interrupting a blue-green rollout leaves both colours up. The workflow token has `contents: read` only. Deploy authority comes from `FLY_API_TOKEN`.

### Rename-safety test

`test/deploy_workflow_test.exs` is a repository lint rather than a unit test. It reads `.github/workflows/deploy.yml` and refutes that it contains any rename placeholder (`McEmcommWeb`, `McEmcomm`, `mc_emcomm`, `mc-emcomm`). The reason is that `mix mc_emcomm.rename` would silently leave a hard-coded placeholder behind. If you need an app-specific value in the deploy workflow, take it from a repository variable or secret, as with `FLY_APP`. Note that comments count, because the test scans the whole file contents.

## OpenWiki update workflow (`openwiki-update.yml`)

This workflow keeps the generated `openwiki/` wiki current without a human running the CLI. It is independent of `ci.yml` and `deploy.yml`: it does not trigger on pushes, and it does not deploy itself.

**Triggers, permissions and concurrency.** It runs on `workflow_dispatch` and on a daily cron (`0 8 * * *`). The `openwiki-update` concurrency group has `cancel-in-progress: false`, so overlapping runs queue instead of cancelling each other. Unlike the other workflows, the token has `contents: write`, because the job commits and pushes to `trunk` directly (there is no `pull-requests` permission any more), `pages: write`, so the job can ask GitHub Pages to rebuild after it pushes, and `id-token: write`, so the job can request a GitHub OIDC token that the Claude API exchanges for a short-lived access token (Workload Identity Federation). The permissions are declared at workflow level, so both jobs below get them.

**Two jobs.** A cheap `check` job decides whether OpenWiki has anything to do, and the `update` job (`needs: check`, gated by `if: needs.check.outputs.changed == 'true'`) does the work. The split exists because OpenWiki's own docs commits move `trunk`'s `HEAD` every day, so `HEAD` alone is not a signal that the code changed.

### `check` job: last-update comparison

1. `actions/checkout` pinned to `ref: trunk` with `fetch-depth: 0`, so the last-documented commit is reachable.
2. The `Compare source changes with the last documented commit` step (id `changes`) reads `.gitHead` from `openwiki/.last-update.json` with `jq`. It sets the job output `changed` as follows:
   - `true` if the file or field is missing, or the recorded commit no longer exists locally (`git cat-file -e`). The log says "No usable last-documented commit; running OpenWiki."
   - `true` if `git diff --name-only "$last" HEAD -- . ':(exclude)openwiki' ':(exclude)docs'` lists any file. The first 50 paths are printed.
   - `false` otherwise ("No source changes ... skipping OpenWiki.").

Only `openwiki/` and `docs/` are excluded from the comparison. A change to anything else since the last documented commit, including `AGENTS.md` or `CLAUDE.md` or the workflow file itself, counts as a source change and triggers a run. When `changed` is `false` the `update` job is skipped entirely: no model call, no proxy, no export and no Pages rebuild request.

```mermaid
sequenceDiagram
  participant Job as update job
  participant Proxy as anthropic-wif-proxy (127.0.0.1:8787)
  participant GH as GitHub OIDC endpoint
  participant API as Claude API
  Job->>Proxy: start in background, wait for ready file
  Proxy->>GH: request OIDC JWT (audience https://api.anthropic.com)
  Proxy->>API: POST /v1/oauth/token (jwt-bearer grant)
  API-->>Proxy: short-lived access token
  Proxy-->>Job: ready file written
  Job->>Proxy: openwiki code --update (placeholder X-Api-Key)
  Proxy->>API: same request with Authorization Bearer
```

### `update` job steps, in order

1. `actions/checkout` pinned to `ref: trunk` with `fetch-depth: 0` (a second checkout, since jobs do not share a workspace). The full history is required so `openwiki code --update` can diff `HEAD` against the commit it last documented. A shallow clone hides that commit and the update would run against an empty change summary.
2. Node.js 22, then a global `npm install` of pinned `openwiki@0.9.0` plus optional `mermaid@11.16.0` and `jsdom@29.1.1`, which add high-fidelity validation of Mermaid diagrams.
3. The federation proxy (`.github/scripts/anthropic-wif-proxy.mjs`, see below) is started in the background with `nohup`. The step polls up to 30 seconds for the ready file and fails the job, with an error annotation pointing at the Claude Console authentication history, if the proxy dies or the first token exchange fails. The rule, organization, service-account and workspace ids come from repository variables (`ANTHROPIC_FEDERATION_RULE_ID`, `ANTHROPIC_ORGANIZATION_ID`, `ANTHROPIC_SERVICE_ACCOUNT_ID`, `ANTHROPIC_WORKSPACE_ID`). No Anthropic API key is stored as a secret.
4. `openwiki code --update --print` (step id `openwiki`, `continue-on-error: true`) with `OPENWIKI_PROVIDER=anthropic`, `OPENWIKI_MODEL_ID` set to `claude-sonnet-5-5`, `ANTHROPIC_BASE_URL=http://127.0.0.1:8787` (the local proxy) and `ANTHROPIC_API_KEY=wif-proxy-placeholder`. The key is not a credential; OpenWiki only requires the variable to be set, and the proxy strips it. The workflow no longer passes any LangSmith variables, so the run is not traced to LangSmith.
5. `rm -f -- openwiki/.run.json` removes transient run state so it never gets committed. It runs under `!cancelled()`, so it also runs after a failed generation.
6. `Export static site to docs/` runs only when generation succeeded. `openwiki visualize openwiki --export docs` writes the static site, and `touch docs/.nojekyll` makes Pages serve the files as-is without a Jekyll build. The export stamps `docs/graph.json` with a `generatedAt` time, so if that file is already committed and differs only in that line (`git diff --quiet -I'"generatedAt":'`), the step restores the committed copy with `git checkout`. This keeps a run that regenerated nothing meaningful from producing a commit.
7. `Push OpenWiki updates to trunk` runs only when the `openwiki` step succeeded. It configures the `github-actions[bot]` identity and stages documentation only: `git add -- openwiki docs AGENTS.md`, plus `CLAUDE.md` only if that file exists (adding a missing path would fail). The workflow file itself is deliberately not staged, so OpenWiki can never rewrite its own workflow. If `git diff --cached --quiet` shows nothing staged, the step prints "No OpenWiki changes" and exits 0. Otherwise it commits `docs: update OpenWiki` and runs `git push origin HEAD:trunk`. There is no force-push: if `trunk` advanced during generation the push is rejected and the run fails, to be rerun.
8. `Rebuild GitHub Pages` also requires a successful generation, with `GH_TOKEN` set to the job's `github.token`. Pushes made with `GITHUB_TOKEN` do not start a Pages build, so the step calls the API itself: if `gh api repos/$GITHUB_REPOSITORY/pages` succeeds it POSTs to `repos/$GITHUB_REPOSITORY/pages/builds`, otherwise it prints that Pages is not enabled and skips. It runs even when the push step found nothing to commit, so a rerun that gets past the `check` job repairs a failed Pages build. On a day when `check` reports no source changes, the whole `update` job is skipped, so a manual rerun only reaches this step if the comparison finds changes.
9. A final `Propagate OpenWiki failure` step runs `exit 1` when the `openwiki` step's outcome was `failure`.

**Failure semantics.** Generation is `continue-on-error`, but the export, commit-and-push and Pages steps all require a successful outcome. A failed generation therefore exports, commits, pushes and rebuilds nothing: no partial pages reach `trunk`, the transient run state is still removed, and the final step marks the job failed so the problem stays visible. Because there is no pull request, a successful run lands docs on `trunk` with no review gate. Third-party actions are pinned to commit SHAs.

### Static export and ignore files

The `docs/` directory is generated output served by GitHub Pages, so two ignore files keep it out of other pipelines:

- `.openwikiignore` lists `docs/`, so OpenWiki does not treat its own static export as source material when it documents the repository.
- `.dockerignore` excludes `/docs/` from the Docker build context, since the export is not part of the app image. It also still excludes `.git` except `HEAD` and `refs`, test and build artifacts, `deps`, and the built static assets that the image rebuilds itself.

Do not hand-edit `docs/`; the next scheduled run overwrites it from `openwiki/`.

### Claude API federation proxy (`anthropic-wif-proxy.mjs`)

OpenWiki accepts only a static `ANTHROPIC_API_KEY`, while the Claude API is reached here through Workload Identity Federation. The script is a small dependency-free Node HTTP server that bridges the two.

- **Startup.** It exits immediately if any of `ACTIONS_ID_TOKEN_REQUEST_URL`, `ACTIONS_ID_TOKEN_REQUEST_TOKEN` (both provided by GitHub when the job has `id-token: write`), `ANTHROPIC_FEDERATION_RULE_ID`, `ANTHROPIC_ORGANIZATION_ID` or `ANTHROPIC_SERVICE_ACCOUNT_ID` is unset. It then performs one token exchange before listening, so a misconfigured rule fails the workflow step clearly. Only after the exchange does it listen on `127.0.0.1` (port `ANTHROPIC_WIF_PROXY_PORT`, default 8787) and write the ready file named by `ANTHROPIC_WIF_READY_FILE`.
- **Token exchange.** Each exchange fetches a fresh GitHub OIDC JWT for the audience (`ANTHROPIC_WIF_AUDIENCE`, default `https://api.anthropic.com`), because Anthropic rejects a reused `jti`. It then POSTs it to `/v1/oauth/token` with the `jwt-bearer` grant and the rule, organization, service-account and optional workspace ids. Federated tokens live only minutes, so the proxy refreshes when less than 120 seconds remain; concurrent callers share one in-flight exchange.
- **Request forwarding.** For every request the proxy drops hop-by-hop headers plus the placeholder `x-api-key` and any incoming `authorization`, sets `Authorization: Bearer <token>`, and forwards to the upstream (`ANTHROPIC_WIF_UPSTREAM`, default `https://api.anthropic.com`). A `401` triggers a single forced re-exchange and retry. Response bodies are streamed back, and a client disconnecting mid-stream does not crash the proxy. Upstream failures return a `502` JSON error, and `/__wif_proxy/health` answers `ok`.
- **Secrecy.** Neither token is written to stdout, stderr or disk. Logs record only the refresh and its lifetime, and error output from a failed exchange is truncated to 500 characters.

### Interaction with `AGENTS.md`

`AGENTS.md` is both an input to CI and an output of this workflow, so the two must not conflict:

- OpenWiki maintains its own block in `AGENTS.md`, delimited by `<!-- OPENWIKI:START -->` and `<!-- OPENWIKI:END -->`. It tells agents to treat `openwiki/` as optional just-in-time context (use `openwiki_search` and `openwiki_read` when retrieval tools exist, otherwise start from `openwiki/quickstart.md`), to treat source and tests as authoritative, and not to hand-edit generated pages. This block sits after the `<!-- usage-rules-end -->` marker, outside the managed section that `usage_rules` maintains, so the two writers own separate regions of the same file.
- The `mix usage_rules.sync --check` drift guard in `ci.yml` (and in `prepush.ci`) compares the usage_rules-managed section as configured by `usage_rules/0` in `mix.exs`. It targets `AGENTS.md` with `usage_rules:all`, `phoenix:all` and `~r/^phoenix_/`. After a dependency change, run `mix usage_rules.sync` and commit the result; do not edit inside the managed markers by hand.
- The bridge check requires `CLAUDE.md` and `GEMINI.md` to each contain a line that is exactly `@AGENTS.md`. `CLAUDE.md` currently consists of just that line, which is why the update workflow stages `CLAUDE.md` when present (an OpenWiki run may touch it) and why a run that rewrites it must keep the bridge line.

Since the workflow now pushes straight to `trunk`, the bridge and drift checks do not gate its commits ahead of time (there is no pull request to run `ci.yml` against). A bad `AGENTS.md` or `CLAUDE.md` rewrite would surface only afterwards, so keep the generated block outside the usage_rules markers and the bridge line intact. Note also that pushes made with the default `GITHUB_TOKEN` do not start new workflow runs under GitHub's rules, so such a commit would not by itself trigger CI, the CI-chained deploy or a Pages build. That is why the workflow requests the Pages build explicitly.

## Operational notes and failure modes

- **Deploy did not start.** Check, in order: `FLY_APP` is unset, CI was triggered by a pull request or a fork, CI concluded with something other than `success`, or the branch is not the default branch. Each makes the job skip silently, not fail.
- **Deploy fails immediately with a missing-token error.** `FLY_APP` is set but the `FLY_API_TOKEN` secret is not.
- **CI passes locally but fails remotely.** The likely causes are that `prepush.ci` has drifted from `ci.yml`, or that you ran only `precommit`, which skips audit, sobelow, usage_rules, coverage and dialyzer.
- **CI-only failures after dependency changes.** Run `mix usage_rules.sync` and commit the result, and `mix deps.unlock --unused` for lock cleanup.
- **OpenWiki run red or no docs commit.** If the proxy step fails, check that the four `ANTHROPIC_*` repository variables are set and match a federation rule in the Claude Console (there is no `ANTHROPIC_API_KEY` secret to check). A failed generation pushes nothing, so rerun the workflow. A rejected `git push` means `trunk` advanced during generation; rerun rather than force-push. "No OpenWiki changes" in the log is a normal success. If the `update` job shows as skipped, the `check` job found no changes outside `openwiki/` and `docs/` since the commit recorded in `openwiki/.last-update.json`; this is also normal. If the site looks stale after a green run, check that GitHub Pages is enabled (otherwise the rebuild step is skipped) and rerun, since the rebuild request is made even when nothing was pushed.
- **Local Postgres versus CI.** `SPEC.md` notes that local dev pins a different PostGIS minor version (`17-3.6-alpine`) from CI's `17-3.5`. The same PostgreSQL major is a deliberate tolerance.
