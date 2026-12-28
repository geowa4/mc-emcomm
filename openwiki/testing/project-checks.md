---
type: testing
title: Project Checks and Contract Tests
description: The executable conventions of mc_emcomm - the seven Credo checks MC0001 to MC0007, the test/project consistency tests, and the schema, route, MCP tool and template contract tests. Covers what each one refuses, what to do when it fails, how to make an exception, and how to add a new check.
tags: [testing, credo, conventions, contract-tests, licensing, agents-md, ci]
verified:
  - by: openwiki/0.11.0
    at: 2026-12-28T18:47:51.315Z
sources:
  - id: openwiki-source-48eda04c6ae615dddb2e46a3
    resource: repo://.claude/skills/write-migration/SKILL.md
  - id: openwiki-source-6cad4b8eed1eda2e4658d2d0
    resource: repo://.credo.exs
  - id: openwiki-source-bf5be0c9253ed1d07b502e10
    resource: repo://.githooks/pre-commit
  - id: openwiki-source-bea4f5de16089e6c6d9ac38e
    resource: repo://credo/cast_programmatic_field.ex
  - id: openwiki-source-e25c4cd9f03179288b97c35b
    resource: repo://credo/safe_migration.ex
  - id: openwiki-source-ed0dcab007a2a1161210d5b8
    resource: repo://lib/mc_emcomm/mcp/tool.ex
  - id: openwiki-source-f0afe76aa9dbdb89f1e3f95f
    resource: repo://lib/mc_emcomm/mcp/tools/registry.ex
  - id: openwiki-source-19fbc20699a8fb92055ed928
    resource: repo://mix.exs
  - id: openwiki-source-c193d40a6466211099cf8338
    resource: repo://SPEC.md
  - id: openwiki-source-e59349c9483699dbaa56c7a3
    resource: repo://test/mc_emcomm_web/route_policy_test.exs
  - id: openwiki-source-7b75db19abd4724f9368130e
    resource: repo://test/mc_emcomm_web/template_contract_test.exs
  - id: openwiki-source-8e79a2d91b82b589cc7e7fe1
    resource: repo://test/mc_emcomm/mcp/tool_catalog_test.exs
  - id: openwiki-source-f067984a755eec8f8d1c18b2
    resource: repo://test/mc_emcomm/schema_contract_test.exs
  - id: openwiki-source-20e5af8cbe5e70d17cb54a6e
    resource: repo://test/mc_emcomm/state_race_test.exs
  - id: openwiki-source-95033c4389f7f9e1917b79de
    resource: repo://test/project/dependencies_test.exs
  - id: openwiki-source-fc90815399c0f83f610478c8
    resource: repo://test/project/docs_test.exs
  - id: openwiki-source-52ab31bc2ae057623128b58f
    resource: repo://test/project/pipeline_test.exs
  - id: openwiki-source-33d14ebf5ff23e2d6595cb42
    resource: repo://test/support/race_case.ex
generated: { by: "openwiki/0.11.0", at: "2026-12-28T18:47:51.315Z" }
---

# Project Checks and Contract Tests

Conventions in this repository are enforced rather than described. A rule that a program can decide is a Credo check or a test, and its failure message says what to do instead. `AGENTS.md` keeps only what no check can express: run `mix precommit`, do not override a MUST in `SPEC.md`, and where the documents are. When you want to add a rule, add a check first; text in `AGENTS.md` is loaded into every agent session.

Everything here runs in `mix precommit`: the Credo checks through `credo --strict`, the rest through `test`. Credo also runs in the pre-commit hook.

```mermaid
flowchart LR
    Rule["A convention"] --> Q{"Can a program decide it?"}
    Q -- "from one file's syntax" --> Credo["Credo check in credo/"]
    Q -- "from the running app or database" --> Contract["Contract test"]
    Q -- "from files that must agree" --> Project["test/project"]
    Q -- "no: intent or policy" --> Spec["SPEC.md, or one line in AGENTS.md"]
    Credo --> Gate["mix precommit"]
    Contract --> Gate
    Project --> Gate
```

Caption: where a convention belongs.

## Credo checks

The checks live in `credo/*.ex`, outside `lib/`, so they are never compiled into the release. `.credo.exs` loads them with `requires: ["./credo/*.ex"]` and holds their configuration. `mix credo explain MC0004` prints the reasoning and the accepted form.

| Id | Check | Refuses | Do instead |
|---|---|---|---|
| `MC0001` | `Boundaries` | Another HTTP client than Req; `Repo` or `Ecto.Query` in `lib/mc_emcomm/mcp/` or `lib/mc_emcomm_web/`; `Process.sleep` in tests | Use `Req`; call or add a context function; synchronize with `:sys.get_state/1` or a monitor |
| `MC0002` | `UserEmailLookup` | Finding a user by the `email` column | `Accounts.get_user_by_email/1`, which knows additional addresses and skips deactivated accounts |
| `MC0003` | `CastProgrammaticField` | A `belongs_to` key, or a privilege or credential column, in `cast/3` | Set it on the struct before the changeset |
| `MC0004` | `SafeMigration` | Renames, drops and type changes; an index on an existing table that is not concurrent; a check constraint that is validated at once | Expand-contract, see [Database Migrations](../workflows/database-migrations.md) |
| `MC0005` | `MarkupAssertion` | Matching a string of markup in a test | `has_element?/2` on an element id; matching visible copy is fine |
| `MC0006` | `AsyncGlobalState` | Changing the application or OS environment, the working directory or global Mox in an `async: true` module | `async: false` |
| `MC0007` | `InlineScript` | A bare `<script>` or an `on*=` handler in a template | A colocated hook; the Content-Security-Policy blocks the rest |

Details that matter when one fires:

- **`Boundaries` rules are data.** Each has `files`, `forbid`, an optional `except` and a `why` that becomes the message. The web layer has two exceptions, the router (it names the repo for LiveDashboard) and the registration LiveView.
- **`CastProgrammaticField` has a `grandfathered` list** of older schemas whose contexts overwrite the ids before casting. The list only ever shrinks.
- **`SafeMigration` starts after the baseline** (`after: 20_260_831_000_000`) and ignores `down/0`. Tables created in the same migration are empty and exempt.
- **An exception** is a `# credo:disable-for-next-line McEmcomm.Credo.<Name>` with its reason beside it. A contracting migration names the deployed commit that stopped using the column.

`test/credo/project_checks_test.exs` runs each check on source it must refuse and source it must accept.

## Files that must agree (`test/project/`)

| Test | Holds together |
|---|---|
| `dependencies_test.exs` | `mix.lock` and the dependency policy: named packages are refused with the reason, and every Hex package has an allowed license |
| `pipeline_test.exs` | The toolchain pins in `ci.yml`, `bootstrap.sh` and `deploy.sh` with `mise.toml`; the PostGIS image in CI and in `mix podman.up`; the steps of CI, `mix prepush` and `mix precommit` |
| `docs_test.exs` | `AGENTS.md`, `CONTRIBUTING.md`, `DEPLOY.md`, `README.md`, `SPEC.md` and every `.claude/skills/*/SKILL.md` with the code: every cited section, function, element id and environment variable exists, and `CONTRIBUTING.md` lists exactly the `MC_EMCOMM_` variables the configuration reads |

**Licenses.** The project is GPL-3.0, so a dependency may be MIT, Apache-2.0, BSD, ISC, or GPL that can be combined with GPL-3.0 (`GPL-2.0-or-later` and the GPL-3.0 forms). GPL-2.0-only cannot be combined with it. AGPL is refused on purpose, because it reaches software that is only served over a network. A package that is locked but not fetched in this environment is skipped.

**Skills.** `docs_test.exs` also requires that each skill's front matter `name` matches its directory, that it has a description, and that `.agents/skills/<name>` is a relative symlink to it, with nothing else in `.agents/skills`. The failure message gives the `ln -s` command. See [Agent Skills](../workflows/agent-skills.md).

**`SafeMigration` is not complete.** It reads one migration's syntax, so it does not catch a new `null: false` column without a default, a unique index or `validate: false` constraint that refuses the old release's writes as soon as it exists, a new enum value, or an extension the stage role cannot create. The `write-migration` skill covers these.

**Section citations.** Code and tests cite `SPEC.md` as §N. Sections keep their numbers and new ones go at the end of the numbered sections. The last is now §34 (Call-sign lookup), so a new section goes after §34, before Appendix B. The introduction of [`SPEC.md`](../../SPEC.md#L7) still says "after §33", which predates §34; do not reuse that number. The docs test fails for a citation that names no section, but it does not check that sentence or detect a duplicated number.

## Contract tests

These read the running application or database, so they see what was built rather than what was written:

- **`test/mc_emcomm/schema_contract_test.exs`** reads the foreign-key rules from PostgreSQL. Rows that record who did something refuse deletion, history keeps its row and forgets the link, and everything else is deleted with its parent. It also requires a GiST index on points searched by distance, and `redact: true` on every stored credential.
- **`test/mc_emcomm_web/route_policy_test.exs`** walks the router. A route outside `/app`, `/admin` and `/dev` must be listed as open, for any logged-in account, or for machines, and each tier must have its pipeline, `live_session` and `on_mount` hook. `/app/profile` is a tier of its own (`:profile`, with `:require_profile`), because pending members may open it; every other `/app` path must use `:require_member`. Machine endpoints must not go through the `:browser` pipeline. Every `live_session` except LiveDashboard's keeps `ActiveNet`. See [Permissions and Tiers](../concepts/permissions-and-tiers.md).
- **`test/mc_emcomm/mcp/tool_catalog_test.exs`** holds each MCP tool's scope, role and effect (read, write, destructive). The role is the lowest tier that may call the tool: `:pending`, `:member` or `:admin`. Only `get_my_profile` and `update_my_profile` are in the pending tier, which also admits members waiting for approval and is reserved for the caller's own profile. A new tool, or one whose scope, role or effect changes, fails until the table says so. The test also limits names to snake case of at most 30 characters, and requires a title, a description and `openWorldHint: false`. See [Adding an MCP Tool](../workflows/adding-an-mcp-tool.md).
- **`test/mc_emcomm_web/template_contract_test.exs`** reads the templates: an id that a template refers to exists, every form has an id, and every event a LiveView binds has a handler.

When one of these fails after an intended change, decide whether the rule still holds, and then edit the list in the test. That edit is what a reviewer looks at.

## Races

`test/support/race_case.ex` (`McEmcomm.RaceCase`) runs two operations on two real database connections in a fixed order, which the SQL sandbox cannot do because a test has one connection there. The second operation starts right after the first query of the first operation that matches a given pattern. If no query matches, the test fails and asks for the pattern to be updated.

[`state_race_test.exs`](../../test/mc_emcomm/state_race_test.exs) uses it for these cases:

| Area | What arrives together | What must hold |
|---|---|---|
| Nets | A check-in and the end of the net | No check-in is left open on the ended net |
| Nets | Two ends of one net | One succeeds, the other gets an error |
| Nets | Two check-ins with one tactical call sign | One open check-in holds it |
| Positions | An assignment and a deactivation | The inactive member holds no position |
| Email addresses | Confirming an additional address and registering with it | The address belongs to one account |
| Two-factor | Two wrong authenticator codes | Both count as failures |
| Two-factor | One valid code submitted twice | One session is opened |
| OAuth | One refresh token used twice | One request gets 200, the other 400, and no token stays live |
| OAuth | A rotation and a replay of the previous token | The replay is refused and no token stays live, including the pair being issued |

Its tests commit and then empty the tables, so they are never `async`, and two test runs must not share a database. `state_invariants_test.exs`, one for the contexts and one for the web layer, covers the sequential half: stale structs and pages left open.

## Adding a check

1. Write it in `credo/` with the next `MC` id, a `check:` explanation that shows the accepted form, and an entry in `.credo.exs`. Prefer a new rule under `Boundaries` when the convention is "this module does not belong here".
2. Add a case that it refuses and a case that it accepts to `test/credo/project_checks_test.exs`.
3. If it needs the application or the database, write a contract test instead.
4. Make the message say what to do. It is the only documentation most readers will see.

See also [Test Strategy](test-strategy.md), [Change Checklist](../workflows/change-checklist.md) and [CI and Deployment Guards](../operations/ci-and-deploy-pipeline.md).
