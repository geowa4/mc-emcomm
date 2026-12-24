---
type: workflow
title: "Making a Change: Checklist"
description: End-to-end checklist for an agent or contributor changing this repository. It covers reproducing with the narrowest test, following conventions, running mix precommit, what a new dependency must satisfy, the precommit vs prepush vs CI differences, the CLAUDE.md bridge check, commit rules, and which docs to keep in sync.
tags: [workflow, checklist, precommit, prepush, ci, dependencies, agents-md, contributing, git-hooks]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-24T18:08:48.884Z
sources:
  - id: openwiki-source-e861243df8e6d1148ae35cb0
    resource: repo://.claude/skills/deploy-stage/SKILL.md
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
  - id: openwiki-source-b64d8f21cdd0d721a145c34a
    resource: repo://credo/markup_assertion.ex
  - id: openwiki-source-1a6effb048d19cdd34576d31
    resource: repo://DEPLOY.md
  - id: openwiki-source-19fbc20699a8fb92055ed928
    resource: repo://mix.exs
  - id: openwiki-source-c193d40a6466211099cf8338
    resource: repo://SPEC.md
  - id: openwiki-source-92963c5f6983e09757957fff
    resource: repo://test/deploy_workflow_test.exs
  - id: openwiki-source-95033c4389f7f9e1917b79de
    resource: repo://test/project/dependencies_test.exs
  - id: openwiki-source-fc90815399c0f83f610478c8
    resource: repo://test/project/docs_test.exs
  - id: openwiki-source-52ab31bc2ae057623128b58f
    resource: repo://test/project/pipeline_test.exs
generated: { by: "claude-code", at: "2026-12-24T18:08:48.884Z" }
---

# Making a Change: Checklist

This page is the short path from "I have a task" to "the change is ready to push" in this Elixir/Phoenix LiveView repository. Most rules are executable: the Mix aliases in `mix.exs`, the project's own Credo checks, and its contract tests (see [Project Checks](../testing/project-checks.md)). `SPEC.md` holds policy, `CONTRIBUTING.md` holds how-to, and `AGENTS.md` is a short pointer to both.

```mermaid
flowchart TD
    A["Read the relevant CONTRIBUTING section"] --> B["Reproduce with the narrowest test"]
    B --> C["Make the change following conventions"]
    C --> D{"Dependencies changed?"}
    D -- yes --> E["Check license and refused packages"]
    D -- no --> F["mix precommit"]
    E --> F
    F --> G["Update docs that describe the change"]
    G --> H["Focused commit"]
    H --> I["git push triggers mix prepush if hooks enabled"]
    I --> J["CI on push or pull request"]
```

*The change lifecycle, from reproduction to CI. The hook step only happens when `core.hooksPath` is set.*

## 1. Orient before editing

- Search `SPEC.md` for the area you are touching. `AGENTS.md` says a request does not override a MUST there: say which one it runs into, do what can be done within it, and leave reversing it to the maintainer.
- Read the `CONTRIBUTING.md` section that matches, for example "Database & migrations" or "Inbound webhooks".
- Decisions that have been made, and what holds each one:
  - `Req` is the only HTTP client (`MC0001`, `dependencies_test.exs`).
  - No MCP or OAuth framework, no `svix`, no job framework (`dependencies_test.exs`).
  - Dependencies are MIT, Apache-2.0, BSD, ISC or GPL-3.0 compatible GPL (`dependencies_test.exs`).
  - Users are looked up with `Accounts.get_user_by_email/1` (`MC0002`).
  - Programmatically set fields such as `user_id` stay out of `cast/3` (`MC0003`).
  - Login is required at confirmation, TOTP is verified only in `UserSessionController.verify_two_factor/2`, and the account-merge protections stay (`SPEC.md` §24, §29, and their tests).
- Deciding from a row's state and then writing? Do both under a lock on that row, and test it with `McEmcomm.RaceCase`.
- Schema or migration change? Stop and follow [Database Migrations](database-migrations.md). Old and new code share the database during a deploy (the stage `deploy.sh` migrates before it restarts the running release), which makes expand-contract mandatory. The `write-migration` skill is the procedure.
- New page or route? Follow [Adding a LiveView or Route](adding-a-liveview-or-route.md).
- Is there a skill for it? `.claude/skills/` holds the procedures for stage and for common development tasks; see [Agent Skills](agent-skills.md).

## 2. Reproduce with the narrowest test

Reproduce the problem with the narrowest test first, then run the full gate. Commands from `CONTRIBUTING.md` § Testing:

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
- Prefer `start_supervised!/1`, `Process.monitor/1` and `:sys.get_state/1` over `Process.sleep/1`, which `MC0001` refuses in tests.
- Coverage ignores certain modules (dev tooling, `McEmcomm.Release`, test support, `McEmcomm.Storage.S3`). If new code can only be exercised outside the sandbox, the exclusion list in `test_coverage/0` in `mix.exs` is where that is decided. Do not add to it casually.

## 3. Follow conventions while editing

- Conventions are checked, not listed. Run `mix credo` while you work; `mix credo explain MC0003` prints a check's reasoning and the accepted form. A justified exception is a `# credo:disable-for-next-line` with its reason.
- Create migrations with `mix ecto.gen.migration name_with_underscores`, so the timestamp and conventions are right.
- Release-time operator commands belong in `McEmcomm.Release`. Do not run `mix ecto.migrate` on a prod box.
- Any absolute URL (emails, canonical links, sitemap, QR codes) must derive from `PHX_HOST` / `MC_EMCOMM_QR_BASE_URL`, not from the request.
- New runtime configuration is read from environment variables in `config/runtime.exs`. Never commit secrets.
- Tidewave MCP (dev only, `http://localhost:4000/tidewave/mcp`) can evaluate code, read logs and query the dev database while you work.

## 4. Dependency changes

- `test/project/dependencies_test.exs` reads `mix.lock` and each package's metadata. It refuses a list of packages with the reason for each (another HTTP client, an MCP or OAuth framework, a job framework, `svix`, a user-agent parser), and any license other than MIT, Apache-2.0, BSD, ISC or GPL that can be combined with GPL-3.0. The project itself is GPL-3.0.
- AGPL and GPL-2.0-only are refused deliberately. Ask the maintainer rather than extending the list.
- After removing or changing a dependency, restart a running dev server: it recompiles code, not its dependency list.
- Remove stale lock entries. `mix deps.unlock --check-unused` is part of `precommit`.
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
| `mix prepush` (`prepush.ci`) | `.githooks/pre-push`, or by hand | `deps.get`, `audit`, format check, unused-deps check, `compile --warnings-as-errors`, `credo --strict`, `sobelow --config`, CLAUDE.md bridge check, `test --cover`, dialyzer (in `MIX_ENV=dev`) |
| CI `test` job | push to `main` or `trunk`, and every pull request | The same list as `prepush.ci`, up to `test --cover`, on Ubuntu with a `postgis/postgis:18-3.7` service |
| CI `dialyzer` job | same triggers | `mix dialyzer --format github` in `MIX_ENV=dev` with PLTs cached under `priv/plts` |

Key differences:

- Hooks are **opt-in**: run `git config core.hooksPath .githooks` once per clone. Without it nothing runs automatically.
- `precommit` runs tests but skips the audits, sobelow, the bridge check, coverage enforcement and dialyzer. `prepush` adds them, so it is the full local CI mirror.
- The `prepush` entry point re-executes `prepush.ci` under `ulimit -n 10240` when the shell's open-file limit is lower. macOS defaults to 256 and the combined run would fail with `:emfile`. Run `mix prepush`, never `mix prepush.ci` directly.
- `prepush.ci` mirrors `.github/workflows/ci.yml`, and `test/project/pipeline_test.exs` fails when a CI step is missing from it. Edit both together. See [CI and Deployment Guards](../operations/ci-and-deploy-pipeline.md) for the workflow, the deployment lint and coverage configuration.
- Merging to trunk does **not** ship. No workflow deploys; the stage droplet is updated only by a deliberate `deploy/do/git-push.sh HOST`, which the `deploy-stage` skill runs when the user asks for a deploy (see [Deployment and Configuration](../operations/deployment-and-configuration.md)). Do not add a `deploy*.yml` workflow that triggers on `push`, `workflow_run` or `schedule`: `test/deploy_workflow_test.exs` fails on it. Changes under `deploy/do/` must keep `test/deploy_scripts_test.exs` passing (executable, `bash -n` and `shellcheck` clean), and a toolchain bump changes `mise.toml`, `.github/workflows/ci.yml`, `deploy/do/bootstrap.sh` and `deploy/do/deploy.sh` together (`pipeline_test.exs`).

## 7. The CLAUDE.md bridge check

`CLAUDE.md` is a bridge file for Claude Code, which loads it by name. It must contain a line that is exactly `@AGENTS.md`, which makes the agent pull in `AGENTS.md`, and it currently contains just that line. There is no bridge for other agents: the former `GEMINI.md` was removed.

The guard exists in two forms that should agree:

- CI step "Verify CLAUDE.md bridge": `grep -qxF '@AGENTS.md' CLAUDE.md`.
- `check_agents_md_bridge/1` in `mix.exs` (part of `prepush.ci`), which reads the file, splits on newlines and raises ``CLAUDE.md is missing the `@AGENTS.md` bridge line`` if the exact line is absent.

Consequences: `precommit` does not check this. Never put agent instructions into `CLAUDE.md`, because `AGENTS.md` is the single source. Do not rename or delete the file, and keep `@AGENTS.md` alone on its own line. Because the match is whole-line, indenting it or appending text breaks the check.

## 8. Keep docs in sync

| If you change… | Update |
|---|---|
| Behaviour that `SPEC.md` specifies (tiers, routes, data rules, MCP/OAuth) | `SPEC.md`, in the same change. It is normative (RFC 2119 keywords) and holds intent, permissions and policy; it does not repeat columns, routes, tools or environment variables. Code and tests cite it by section number such as `§28`, so sections keep their numbers and new ones go after §33. `test/project/docs_test.exs` checks the citations, functions and element ids it names |
| Setup, commands, testing stack, DB rules, webhooks, MCP how-to, observability, config variables, privacy | `CONTRIBUTING.md`. Its configuration table lists the application-specific environment variables, so add new ones there and in `config/runtime.exs`; `docs_test.exs` compares the two |
| Who may reach a route, or an MCP tool's scope or role | The list in `route_policy_test.exs` or `tool_catalog_test.exs` |
| An always-on agent rule (a "never do X") | A Credo check or a contract test. Only a decision that no check can express goes in `AGENTS.md`, above the OpenWiki block |
| The CI workflow | `.github/workflows/ci.yml` **and** `prepush.ci` in `mix.exs`, plus the `precommit`/`prepush` mentions in `AGENTS.md` and `CONTRIBUTING.md` if the gate's meaning changes |
| A procedure on stage or in development (deploying, provisioning, database work, accounts, secrets, running the app) | The skill in `.claude/skills/` that owns it, and its script. `DEPLOY.md` and `CONTRIBUTING.md` hold only the reference and a pointer |
| Stage resources, file locations, units or variables | `DEPLOY.md` |
| A new operator command in `McEmcomm.Release` | The `stage-accounts` skill, or the skill whose task it serves |
| User-facing description | `README.md` |

`AGENTS.md` and `CONTRIBUTING.md` split responsibility. The former is a short pointer, loaded into every agent session. The latter holds the reference, and procedures are skills. Do not duplicate detail between them. Cite by section instead.

The generated `openwiki/` pages are not hand-edited. Source and docs are updated, and the wiki is regenerated.

## 9. Commit and push

- Make focused, imperative commits. Never commit generated artifacts, `_build`, `deps`, or secrets.
- `mix sync` fetches and rebases the current branch onto origin's default branch. It lives in `dev/` and is dev/test only. A conflicting rebase is left in progress for you to resolve, and the task fails.
- Pushing with hooks enabled runs the full `mix prepush`, which includes the dialyzer run and so can be slow. It is the best predictor of CI.

## 10. Quick pre-push checklist

1. Narrow test reproduces, then passes.
2. New or changed behaviour has a test asserting element IDs, not raw HTML.
3. Migration (if any) is additive and expand-contract safe. See [Database Migrations](database-migrations.md).
4. Dependencies changed → `mix test test/project/dependencies_test.exs` passes.
5. `mix precommit` is clean.
6. `mix prepush` is clean, or at minimum you accept the audit, sobelow, coverage and dialyzer risk.
7. `SPEC.md`, `CONTRIBUTING.md` and other docs from the table above are updated.
8. `CLAUDE.md` still contains the exact line `@AGENTS.md`.
9. No secrets, build output or unrelated files are staged. The commit message is imperative and focused.

## Related pages

- [CI and Deployment Guards](../operations/ci-and-deploy-pipeline.md)
- [Test Strategy](../testing/test-strategy.md)
- [Adding a LiveView or Route](adding-a-liveview-or-route.md)
- [Database Migrations](database-migrations.md)
