---
type: workflow
title: "Making a Change: Checklist"
description: End-to-end checklist for an agent or contributor changing this repository. It covers reproducing with the narrowest test, following conventions, running mix precommit, syncing usage_rules, the precommit vs prepush vs CI differences, the CLAUDE.md/GEMINI.md bridge check, commit rules, and which docs to keep in sync.
tags: [workflow, checklist, precommit, prepush, ci, usage-rules, agents-md, contributing, git-hooks]
verified:
  - by: openwiki/0.11.0
    at: 2026-12-23T00:08:38.420Z
sources:
  - id: openwiki-source-bf5be0c9253ed1d07b502e10
    resource: repo://.githooks/pre-commit
  - id: openwiki-source-baf30c604828cfde90a8ab63
    resource: repo://.githooks/pre-push
  - id: openwiki-source-164e2da859b5277df81c7d94
    resource: repo://.github/workflows/ci.yml
  - id: openwiki-source-8037e2358a2c4f9b2c722a11
    resource: repo://AGENTS.md
  - id: openwiki-source-a2371d6362e5db4bc834ad03
    resource: repo://CLAUDE.md
  - id: openwiki-source-f317ee207e1653d2033c81a4
    resource: repo://CONTRIBUTING.md
  - id: openwiki-source-1a6effb048d19cdd34576d31
    resource: repo://DEPLOY.md
  - id: openwiki-source-19fbc20699a8fb92055ed928
    resource: repo://mix.exs
  - id: openwiki-source-23775c3de52f3ab95a13cb8b
    resource: repo://README.md
  - id: openwiki-source-c193d40a6466211099cf8338
    resource: repo://SPEC.md
  - id: openwiki-source-92963c5f6983e09757957fff
    resource: repo://test/deploy_workflow_test.exs
generated: { by: "pi", at: "2026-12-23T00:08:38.420Z" }
---

# Making a Change: Checklist

This page is the short path from "I have a task" to "the change is ready to push" in this Elixir/Phoenix LiveView repository. The rules come from three places: `AGENTS.md` (always-loaded agent rules), `CONTRIBUTING.md` (the detail those rules point to), and the Mix aliases in `mix.exs`. Where they overlap, `mix.exs` and `.github/workflows/ci.yml` are the executable truth.

```mermaid
flowchart TD
    A["Read the relevant CONTRIBUTING section"] --> B["Reproduce with the narrowest test"]
    B --> C["Make the change following conventions"]
    C --> D{"Dependencies changed?"}
    D -- yes --> E["mix usage_rules.sync and commit AGENTS.md"]
    D -- no --> F["mix precommit"]
    E --> F
    F --> G["Update docs that describe the change"]
    G --> H["Focused commit"]
    H --> I["git push triggers mix prepush if hooks enabled"]
    I --> J["CI on push or pull request"]
```

*The change lifecycle, from reproduction to CI. The hook step only happens when `core.hooksPath` is set.*

## 1. Orient before editing

- Read the `CONTRIBUTING.md` section that matches the area you are touching. `AGENTS.md` says this explicitly for database work, inbound webhooks, the MCP connector, and deployment.
- Re-verify tool and dependency versions at bootstrap. `AGENTS.md` warns it "may lag reality"; the toolchain is pinned in `mise.toml`.
- Several areas have hard "do not weaken / do not add" rules in `AGENTS.md`. Check them before designing a solution:
  - Do not add an HTTP client other than `Req`.
  - Do not add an MCP or OAuth framework. New dependencies must be MIT, Apache-2.0, or BSD.
  - Do not add a `svix` dependency. Webhook signature verification is manual on purpose.
  - Do not weaken login-required-at-confirmation, TOTP verification living only in `UserSessionController.verify_two_factor/2`, or the account-merge protections.
  - Never list programmatically set fields such as `user_id` in `cast/3`.
  - Look users up with `Accounts.get_user_by_email/1`, never `Repo.get_by(User, email: ...)`.
- Schema or migration change? Stop and follow [Database Migrations](database-migrations.md). Old and new code share the database during a deploy (the stage `deploy.sh` migrates before it restarts the running release), which makes expand-contract mandatory.
- New page or route? Follow [Adding a LiveView or Route](adding-a-liveview-or-route.md).

## 2. Reproduce with the narrowest test

`AGENTS.md` § Testing: reproduce the problem with the narrowest test first, then run the full gate. Commands from `CONTRIBUTING.md` § Testing:

| Goal | Command |
|---|---|
| One test | `mix test path/to/test.exs:42` |
| One file | `mix test path/to/test.exs` |
| Only previous failures | `mix test --failed` |
| Stop early | `mix test --max-failures n` |
| Coverage | `mix test --cover` (threshold 90% in `mix.exs`) |

Notes that affect how you write the test (see [Test Strategy](../testing/test-strategy.md) for the full stack):

- The `test` alias runs `ecto.create --quiet` and `ecto.migrate --quiet` first, so a new migration is applied automatically on the next run. A running PostGIS Postgres is required (`mix podman.up`, or `mix dev.server` for the whole dev stack).
- Use the Ecto SQL Sandbox. Mark a test `async: true` only when it shares no mutable global state.
- For LiveViews, use `Phoenix.LiveViewTest` and PhoenixTest. Assert on element IDs you added to the template (`element/2`, `has_element?/2`), never on raw HTML strings. Add unique DOM IDs to key elements.
- Object storage is stubbed behind a behaviour with the one Mox mock in `test/support/mocks.ex`; mail and APRS-IS use a test adapter and a fake server instead. Tests never reach real storage, because `McEmcomm.Storage` dispatches to `McEmcomm.StorageMock` in test.
- Prefer `start_supervised!/1`, `Process.monitor/1` and `:sys.get_state/1` over `Process.sleep/1`, per the managed usage rules.
- Coverage ignores certain modules (dev tooling, `McEmcomm.Release`, test support, `McEmcomm.Storage.S3`). If new code can only be exercised outside the sandbox, the exclusion list in `test_coverage/0` in `mix.exs` is where that is decided. Do not add to it casually.

## 3. Follow conventions while editing

- The Elixir, OTP, Ecto, HEEx and LiveView rules live in the **usage_rules managed section** at the bottom of `AGENTS.md`, between `<!-- usage-rules-start -->` and `<!-- usage-rules-end -->`. They are generated, so do not hand-edit them. The separate `<!-- OPENWIKI:START -->` block after the managed section is owned by the OpenWiki workflow, not by `usage_rules`. Consult them before writing code. Look up version-accurate docs with `mix usage_rules.docs Module.fun` and `mix usage_rules.search_docs "<query>"`.
- Create migrations with `mix ecto.gen.migration name_with_underscores`, so the timestamp and conventions are right.
- Release-time operator commands belong in `McEmcomm.Release`. Do not run `mix ecto.migrate` on a prod box.
- Any absolute URL (emails, canonical links, sitemap, QR codes) must derive from `PHX_HOST` / `MC_EMCOMM_QR_BASE_URL`, not from the request.
- New runtime configuration is read from environment variables in `config/runtime.exs`. Never commit secrets.
- Tidewave MCP (dev only, `http://localhost:4000/tidewave/mcp`) can evaluate code, read logs and query the dev database while you work.

## 4. Dependency changes: `usage_rules.sync`

`mix.exs` configures `usage_rules` (`file: "AGENTS.md"`, with `usage_rules:all`, `phoenix:all` and `~r/^phoenix_/`). It renders each dependency's published rules into the managed section of `AGENTS.md`.

- After **any** dependency change, run `mix usage_rules.sync` and commit the resulting `AGENTS.md` diff.
- `mix usage_rules.sync --check` reports drift without writing. CI and `mix prepush` run it and fail on drift, so a forgotten sync passes `precommit` but fails later.
- Also remove stale lock entries. `mix deps.unlock --check-unused` is part of `precommit`.
- `mix audit` (`hex.audit` plus `deps.audit`) fails on any retired package or advisory; none is acknowledged. If one must be, add `--ignore-advisory-ids GHSA-...` to the `audit` alias in `mix.exs` with a reviewed justification beside it, and remove it once a fix ships.

## 5. The quality gate: `mix precommit`

`AGENTS.md`: run `mix precommit` when you are done, and fix everything it reports. The alias (in `mix.exs`, running in `:test` via `cli/0`) runs, in order:

1. `format --check-formatted` (fix with `mix format`)
2. `deps.unlock --check-unused`
3. `compile --warnings-as-errors`
4. `credo --strict`
5. `test` (the whole suite, not just your narrow test)

Dialyzer is **not** part of `precommit`. Run `mix dialyzer` on its own only when investigating a CI failure.

## 6. precommit vs prepush vs CI

There are three layers, each a superset of the previous. Do not treat a green `precommit` as proof that CI will pass.

| Layer | Trigger | What runs |
|---|---|---|
| `.githooks/pre-commit` | `git commit`, if hooks enabled | `mix format --check-formatted` and `mix credo --strict` only. No compile and no tests |
| `mix precommit` | Run by hand when done | format check, `deps.unlock --check-unused`, `compile --warnings-as-errors`, `credo --strict`, `test` |
| `mix prepush` (`prepush.ci`) | `.githooks/pre-push`, or by hand | `deps.get`, `audit`, format check, unused-deps check, `compile --warnings-as-errors`, `credo --strict`, `sobelow --config`, CLAUDE.md/GEMINI.md bridge check, `usage_rules.sync --check`, `test --cover`, dialyzer (in `MIX_ENV=dev`) |
| CI `test` job | push to `main` or `trunk`, and every pull request | The same list as `prepush.ci`, up to `test --cover`, on Ubuntu with a `postgis/postgis:18-3.7` service |
| CI `dialyzer` job | same triggers | `mix dialyzer --format github` in `MIX_ENV=dev` with PLTs cached under `priv/plts` |

Key differences:

- Hooks are **opt-in**: run `git config core.hooksPath .githooks` once per clone. Without it nothing runs automatically.
- `precommit` runs tests but skips the audits, sobelow, both drift guards, coverage enforcement and dialyzer. `prepush` adds them, so it is the full local CI mirror.
- The `prepush` entry point re-executes `prepush.ci` under `ulimit -n 10240` when the shell's open-file limit is lower. macOS defaults to 256 and the combined run would fail with `:emfile`. Run `mix prepush`, never `mix prepush.ci` directly.
- `prepush.ci` is hand-maintained to mirror `.github/workflows/ci.yml`. `mix.exs` says "Keep in sync with the workflow", so if you add, remove or reorder a CI step, edit both. See [CI and Deployment Guards](../operations/ci-and-deploy-pipeline.md) for the workflow, the deployment lint and coverage configuration.
- Merging to trunk does **not** ship. No workflow deploys; the stage droplet is updated only when an operator runs `deploy/do/git-push.sh HOST` (see [Deployment and Configuration](../operations/deployment-and-configuration.md)). Do not add a `deploy*.yml` workflow that triggers on `push`, `workflow_run` or `schedule`: `test/deploy_workflow_test.exs` fails on it. Changes under `deploy/do/` must keep `test/deploy_scripts_test.exs` passing (executable, `bash -n` and `shellcheck` clean), and a toolchain bump changes `mise.toml`, `.github/workflows/ci.yml`, `deploy/do/bootstrap.sh` and `deploy/do/deploy.sh` together.

## 7. The CLAUDE.md / GEMINI.md bridge check

`CLAUDE.md` and `GEMINI.md` are bridge files for agents that load their own named file. Each must contain a line that is exactly `@AGENTS.md`, which makes the agent pull in `AGENTS.md`. `CLAUDE.md` currently contains just that line.

The guard exists in two forms that should agree:

- CI step "Verify CLAUDE.md and GEMINI.md bridges": `grep -qxF '@AGENTS.md' CLAUDE.md && grep -qxF '@AGENTS.md' GEMINI.md`.
- `check_agents_md_bridges/1` in `mix.exs` (part of `prepush.ci`), which reads each file, splits on newlines and raises `"<file> is missing the `@AGENTS.md` bridge line"` if the exact line is absent.

Consequences: `precommit` does not check this. Never put agent instructions into `CLAUDE.md` or `GEMINI.md`, because `AGENTS.md` is the single source. Do not rename or delete either file, and keep `@AGENTS.md` alone on its own line. Because the match is whole-line, indenting it or appending text breaks the check.

## 8. Keep docs in sync

| If you change… | Update |
|---|---|
| Behaviour that `SPEC.md` specifies (tiers, routes, data rules, MCP/OAuth) | `SPEC.md`. It is normative (RFC 2119 keywords), and code comments and tests cite it by section number such as `§28`. Keep existing section numbers stable (§1–§22 are the original numbering, §23–§33 were added later) and add new material in new sections after §33. Appendix C lists the DOM ids, client events and PubSub messages that tests treat as a contract, so update it when you change them |
| Setup, commands, testing stack, DB rules, webhooks, MCP how-to, observability, config variables, privacy | `CONTRIBUTING.md`. Its configuration table lists the application-specific environment variables, so add new ones there and in `config/runtime.exs` |
| An always-on agent rule (a "never do X") | The hand-written part of `AGENTS.md`, above the managed block. Keep it short and put detail in `CONTRIBUTING.md` |
| Dependencies | The managed block of `AGENTS.md`, via `mix usage_rules.sync` only |
| The CI workflow | `.github/workflows/ci.yml` **and** `prepush.ci` in `mix.exs`, plus the `precommit`/`prepush` mentions in `AGENTS.md` and `CONTRIBUTING.md` if the gate's meaning changes |
| Stage deploy on DigitalOcean (`deploy/do/`), first-admin promotion, 2FA reset, DB credential rotation, backups | `DEPLOY.md` (operator runbook) and the matching `McEmcomm.Release` function |
| User-facing description | `README.md` |

`AGENTS.md` and `CONTRIBUTING.md` split responsibility. The former holds the short always-loaded rules and points at sections. The latter holds the how-to. `SPEC.md` states that where it is silent, those two (and `DEPLOY.md`) govern. Do not duplicate detail between them. Cite by section instead.

The generated `openwiki/` pages are not hand-edited. Source and docs are updated, and the wiki is regenerated.

## 9. Commit and push

- Make focused, imperative commits. Never commit generated artifacts, `_build`, `deps`, or secrets.
- The one generated file you **do** commit after a dependency change is `AGENTS.md` (from `usage_rules.sync`).
- `mix sync` fetches and rebases the current branch onto origin's default branch. It lives in `dev/` and is dev/test only. A conflicting rebase is left in progress for you to resolve, and the task fails.
- Pushing with hooks enabled runs the full `mix prepush`, which includes the dialyzer run and so can be slow. It is the best predictor of CI.

## 10. Quick pre-push checklist

1. Narrow test reproduces, then passes.
2. New or changed behaviour has a test asserting element IDs, not raw HTML.
3. Migration (if any) is additive and expand-contract safe. See [Database Migrations](database-migrations.md).
4. Dependencies changed → `mix usage_rules.sync` run and `AGENTS.md` committed.
5. `mix precommit` is clean.
6. `mix prepush` is clean, or at minimum you accept the audit, sobelow, drift, coverage and dialyzer risk.
7. `SPEC.md`, `CONTRIBUTING.md` and other docs from the table above are updated.
8. `CLAUDE.md` and `GEMINI.md` still each contain the exact line `@AGENTS.md`.
9. No secrets, build output or unrelated files are staged. The commit message is imperative and focused.

## Related pages

- [CI and Deployment Guards](../operations/ci-and-deploy-pipeline.md)
- [Test Strategy](../testing/test-strategy.md)
- [Adding a LiveView or Route](adding-a-liveview-or-route.md)
- [Database Migrations](database-migrations.md)
