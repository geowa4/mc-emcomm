---
type: workflow
title: Database Schema Changes and Migrations
description: How to change the Postgres schema safely when old and new code share one database during a deploy - expand-contract sequencing, concurrent index and CHECK constraint rules, the McEmcomm.Release migrator, PostGIS/citext prerequisites, and which files to update alongside a migration.
tags: [migrations, database, ecto, expand-contract, postgis, citext, release, managed-postgres, workflow]
verified:
  - by: openwiki/0.11.0
    at: 2026-12-27T15:13:20.131Z
sources:
  - id: openwiki-source-e861243df8e6d1148ae35cb0
    resource: repo://.claude/skills/deploy-stage/SKILL.md
  - id: openwiki-source-3956cbdebbe68ffaa677bd08
    resource: repo://.claude/skills/stage-database/SKILL.md
  - id: openwiki-source-48eda04c6ae615dddb2e46a3
    resource: repo://.claude/skills/write-migration/SKILL.md
  - id: openwiki-source-6cad4b8eed1eda2e4658d2d0
    resource: repo://.credo.exs
  - id: openwiki-source-0bab16f7cc3ad7df249549d6
    resource: repo://config/config.exs
  - id: openwiki-source-f317ee207e1653d2033c81a4
    resource: repo://CONTRIBUTING.md
  - id: openwiki-source-e25c4cd9f03179288b97c35b
    resource: repo://credo/safe_migration.ex
  - id: openwiki-source-1a6effb048d19cdd34576d31
    resource: repo://DEPLOY.md
  - id: openwiki-source-2a2101abb0d68047b8e73cb5
    resource: repo://deploy/do/deploy.sh
  - id: openwiki-source-c1cbef47a80b279642e4308b
    resource: repo://deploy/do/provision.sh
  - id: openwiki-source-fb5a211c908f2ebf90f34035
    resource: repo://lib/mc_emcomm/accounts/two_factor_throttle.ex
  - id: openwiki-source-5e796e8ebe1b89cb6dfd1e41
    resource: repo://lib/mc_emcomm/postgrex_types.ex
  - id: openwiki-source-a21487de0348af808875a97c
    resource: repo://lib/mc_emcomm/release.ex
  - id: openwiki-source-19fbc20699a8fb92055ed928
    resource: repo://mix.exs
  - id: openwiki-source-576ccf87137431d982546b3e
    resource: repo://priv/repo/migrations/20260831000000_create_initial_schema.exs
  - id: openwiki-source-8a8eff638772f2eec5d657cf
    resource: repo://priv/repo/migrations/20261226190100_widen_operation_rsvp_note.exs
  - id: openwiki-source-d7d713f858e304405e83399d
    resource: repo://priv/repo/migrations/20261227003000_create_users_two_factor_throttles.exs
  - id: openwiki-source-357f2e9c83f416a33a7423bb
    resource: repo://rel/overlays/bin/migrate
  - id: openwiki-source-c193d40a6466211099cf8338
    resource: repo://SPEC.md
generated: { by: "openwiki/0.11.0", at: "2026-12-27T15:13:20.131Z" }
---

# Database Schema Changes and Migrations

**For any schema or migration change, follow the `write-migration` skill** (`.claude/skills/write-migration/SKILL.md`); this page is its background, and `CONTRIBUTING.md` § Database & migrations states the policy. Deploys migrate before restarting, so the old release runs against the new schema, which makes expand-contract mandatory. The Credo check `McEmcomm.Credo.SafeMigration` (`MC0004`) enforces the parts a program can see, and `mix credo explain MC0004` lists the accepted forms. This page connects the rules to the code; if it disagrees with the skill, `CONTRIBUTING.md` or the check, they win.

For the schema itself see [Data Model and Persistence](../architecture/data-model-and-persistence.md); for the deploy pipeline see [Deployment and Configuration](../operations/deployment-and-configuration.md); for the general change process see [Making a Change: Checklist](change-checklist.md).

## Why the rules exist

On the DigitalOcean stage droplet, `deploy/do/deploy.sh` builds the new release, runs `bin/migrate` against the database the old release is still serving, and only then restarts `app.service`. So the old code always runs for a while on the new schema, and a failed restart (or a code rollback by pushing an earlier commit) leaves old code on the new schema indefinitely. `CONTRIBUTING.md` § Deployment adds that old and new code could also run side by side during a rolling restart or with a second instance, although the stage deploy restarts its single instance in place. At every moment either the old code must tolerate the new schema, or the new code must tolerate the old schema; that overlap is the reason expand-contract is required.

```mermaid
sequenceDiagram
    participant Dev as Contributor
    participant Rel as Release command
    participant DB as Postgres
    participant Old as Old code
    participant New as New code
    Dev->>Rel: Deploy N with additive migration
    Rel->>DB: McEmcomm.Release.migrate
    Note over DB,Old: Old code keeps running on the expanded schema
    New->>DB: Starts using new columns or tables
    Old->>DB: Still works, ignores the additions
    Dev->>Rel: Later deploy N+1 with contracting migration
    Rel->>DB: Drop or tighten what no code uses
```

*Expand in one deploy, roll the code out, contract in a later deploy.*

## The rules

Rules 1 to 3 are checked by `SafeMigration` in every migration newer than the baseline, as far as one file's syntax shows them; the rest are from `CONTRIBUTING.md` and the `write-migration` skill.

1. **Expand-contract.** An additive migration may ship in the same deploy as the code that uses it, because the old release ignores the addition. Anything that removes, renames or tightens ships in a later deploy, after the release on stage has stopped using it. Migrations that ship together run together, so splitting them into two files in one deploy does not help. The check refuses `rename` outright, and `remove`, `drop table` and `modify` unless a `# credo:disable-for-next-line McEmcomm.Credo.SafeMigration` names the deployed commit that no longer uses the column.
2. **Concurrent indexes.** Create indexes on live tables with `concurrently: true`, outside a transaction: set both `@disable_ddl_transaction true` and `@disable_migration_lock true` in the migration module. An index on a table created in the same migration is exempt, because the table is empty.
3. **CHECK constraints.** Add them `NOT VALID` first, then `VALIDATE CONSTRAINT` in a later migration.
4. **Slow DDL.** Set `lock_timeout` / `statement_timeout` for potentially slow DDL.
5. **Migration lock.** The Ecto default `migration_lock: :table_lock` is kept. `:pg_advisory_lock` is opt-in via `config :mc_emcomm, McEmcomm.Repo, migration_lock: :pg_advisory_lock`; nothing in `config/` sets it today.
6. **Production runs go through the release.** Migrations run in prod via `McEmcomm.Release.migrate/0` (`bin/migrate`, called by `deploy.sh` before the restart), never `mix ecto.migrate` on a prod box.

### What the check does not see

`mix credo` passes these, but they can break the old release:

- **A new column that is `null: false` without a default.** The old release's inserts fail.
- **A unique index, even a concurrent one, or a `validate: false` constraint.** Both refuse the old release's writes as soon as they exist; they do not wait for the new code.
- **A new enum value.** `Ecto.Enum` in an older release cannot load it, which matters when rolling back.
- **A new PostgreSQL extension.** The stage role may not be allowed to create it, so `doadmin` has to enable it first.

It does refuse a dropped column, but it cannot tell whether the exception you add is justified. Ecto selects every field a schema declares, so the field must be gone from the schema of the release on stage before the column goes, even if no code reads it.

### The baseline and what follows it

The history starts with one baseline migration, `20260831000000_create_initial_schema`. The app was not live when the whole pre-launch history was collapsed into it (2026-12-20, `SPEC.md` §7.24), so it creates the schema directly in its final shape: it enables `citext` and `postgis`, creates every table, and builds every index inside the transaction because the tables start empty. It contains no `NOT VALID` constraints, no concurrent indexes and no `lock_timeout`/`statement_timeout` settings; those rules apply to the migrations that come after it, when tables already hold data.

Collapsing the history was itself not an expand-contract change. Databases created before it are not upgraded in place: they are recreated. In development that is `mix podman.down`, `mix podman.up`, `mix ecto.setup`; on stage it is the "Start the database over" procedure of the `stage-database` skill, which deletes all stage data including the administrator account: stop `app`, delete and recreate `mc_emcomm_stage`, enable the extensions and hand ownership back to `mc_emcomm` as `doadmin`, migrate, and create the first administrator again. Migrating means deploying the commit with the new history, or running `deploy.sh` on the droplet if it already has that commit, because pushing it again does nothing. Once the app is live this is no longer an option, and every change must follow the rules above.

The first migration after the baseline is `20261226190100_widen_operation_rsvp_note`, which turns `operation_rsvps.note` from `varchar(255)` into `text`, because the changeset accepts notes longer than the column held. It is an example of a justified exception to the check:

- `modify` is refused by default, but widening takes nothing away from the running release, so the migration disables the check for that one line and says why in a comment. A `modify` that narrows or tightens still has to wait for a later deploy.
- PostgreSQL does not rewrite the table for `varchar` to `text`, so the lock is brief, and `SET LOCAL lock_timeout = '5s'` makes the migration fail instead of queueing behind a long transaction.
- `down` fails, rather than truncating, once a note longer than 255 characters exists.

The second is `20261227003000_create_users_two_factor_throttles`, which creates `users_two_factor_throttles`, the table that counts wrong authenticator codes per account and login method. It is an example of a purely additive change that needs one deploy and no exception to the check:

- Its header comment says that the old release never reads or writes the table and that no later deploy has anything left to do. The code bears this out: the baseline has no throttle columns that this table replaces, so there is nothing to contract.
- The unique index on `(user_id, primary_factor)` is built inside the transaction, without `concurrently: true`. The check accepts that because the same migration creates the table. The index cannot refuse the old release's writes either, because that release never writes to the table.
- The table is new, but its `user_id` foreign key references the live `users` table, and PostgreSQL has to lock `users` briefly to add the key. The header comment does not mention this. `SET LOCAL lock_timeout = '5s'` makes the migration fail instead of queueing behind a long transaction.
- The foreign key is `on_delete: :delete_all`, so the old release can still delete a user while the table exists.

The pattern to follow for the next migrations:

| Situation | Treatment |
|---|---|
| Brand-new table | Indexes may be built inside the normal transaction, because nothing reads the table during rollout. |
| New `null: false` column | Give it a constant default, or add it nullable and tighten it in a later deploy; otherwise the old release's inserts fail. |
| New nullable column with no default | Catalog-only change in Postgres (no rewrite), so no `lock_timeout` needed; old code never selects it. |
| Index on an existing live table | `concurrently: true` with `@disable_ddl_transaction true` and `@disable_migration_lock true`, in its own migration. A build that fails leaves an invalid index: drop it before retrying, and do not use `create_if_not_exists`, which would accept it. |
| Widening a column's type (`varchar` to `text`) | One deploy, with `lock_timeout` and a commented exception to the check. |
| Dropping or tightening a column | Stop writing and reading it in one deploy; drop or tighten it in a later deploy. |
| Deactivating or merging data | Old code must still behave correctly; do not rely on a new flag alone to enforce a rule the old release still has to respect. |

### Writing a migration

- Generate it with `mix ecto.gen.migration name_using_underscores` so the timestamp and formatting conventions apply.
- Put the expand step and any destructive contract step in separate migrations shipped in separate deploys.
- Document in a header comment why the step is safe while old code is still running, as the existing migrations do.
- Locally, `mix ecto.setup` (create, migrate, seed) and `mix ecto.reset` (drop, then setup) exercise migrations. The `test` alias runs `ecto.create --quiet` and `ecto.migrate --quiet` first, so a new migration is applied on the next `mix test`, which needs a PostGIS Postgres running.

## The release migrator

```mermaid
flowchart TD
    A["deploy/do/deploy.sh after mix release"] --> B["_build/prod/rel/mc_emcomm/bin/migrate"]
    B --> C["rel/overlays/bin/migrate: eval McEmcomm.Release.migrate"]
    C --> D["load_app: start ssl, load app"]
    D --> E["for each repo in ecto_repos"]
    E --> F["Ecto.Migrator.run :up, all: true"]
    F --> G["deploy.sh restarts app.service"]
```

*Production migration path; a failed migration makes `deploy.sh` exit before the restart, so the running service is not restarted and `GIT_SHA` is not updated.*

One caveat: the migrator runs after `mix release --overwrite`, so after a migration failure the release on disk is already the new code. If the app restarts for another reason (a crash or reboot) before the cause is fixed, it runs the new release against the unmigrated schema. The `git push` itself still exits 0, so read its output and check `/healthz/version`. If the code is at fault, commit a fix and push that. If the cause was outside the code, pushing the same commit again does nothing; rerun `deploy.sh` on the droplet with `GIT_SHA` set, as the `deploy-stage` skill describes.

- `rel/overlays/bin/migrate` runs `./mc_emcomm eval McEmcomm.Release.migrate` with `set -eu`; `deploy.sh` (itself `set -euo pipefail`) calls it from the freshly built release.
- `McEmcomm.Release.migrate/0` ensures `:ssl` is started (many platforms require SSL to the database), loads the app, and for every repo in `:ecto_repos` (only `McEmcomm.Repo`, from `config/config.exs`) runs `Ecto.Migrator.run(repo, :up, all: true)` inside `Ecto.Migrator.with_repo/2`. It pattern-matches `{:ok, _, _}`, so a migration error raises and fails the release.
- `McEmcomm.Release.rollback(repo, version)` runs `:down` to a version. It is an emergency tool: rolling back an expand step is only safe if no running code uses it.
- The same module holds operator commands (`promote_admin/1`, `disable_totp/1`, `revoke_connector_tokens/1`), which the `stage-accounts` skill runs on the stage host. New operator commands belong there. Migrations only create schema; nothing in the deploy path seeds an admin.
- `McEmcomm.Release` is excluded from coverage in `mix.exs`. `test/mc_emcomm/release_test.exs` covers the operator commands, not `migrate/0` or `rollback/2`; verify migrations by running them.
- `config/runtime.exs` adds `:inet6` to the database socket options only when `ECTO_IPV6` is `true` or `1`; stage leaves it unset. `DATABASE_URL` lives in `/etc/mc-emcomm/app.env` on the stage host and points at the managed cluster's private host on port 25060, with TLS verified against `DATABASE_CA_CERT_FILE`.
- Database credentials matter for migrations: the role must own the tables and be able to `ALTER TABLE` and lock `schema_migrations`. On stage the app (and so the migrator) connects as `mc_emcomm`, which owns `mc_emcomm_stage` and therefore every table it creates, but is not a superuser. Rotating its credential resets the `mc_emcomm` password and replaces `DATABASE_URL` (`SPEC.md` §16, the `rotate-stage-secrets` skill).

## PostGIS and citext prerequisites

- The baseline migration `20260831000000_create_initial_schema.exs` runs `CREATE EXTENSION IF NOT EXISTS citext` and `CREATE EXTENSION IF NOT EXISTS postgis` (reversal is a no-op). Plain Postgres will not run the app: it stores `geography(Point,4326)` columns (e.g. `members.qth_point`) and geofence-matches with `ST_DWithin`/`ST_Distance`.
- Dev and CI use PostGIS-enabled PostgreSQL 18 (`mix podman.up` runs `postgis/postgis:18-3.7-alpine`; CI uses `postgis/postgis:18-3.7`). The `postgis/postgis` image has no arm64 build, so the podman task pins `linux/amd64`.
- Stage: the database `mc_emcomm_stage` lives on a DigitalOcean managed PostgreSQL 18 cluster, and the app connects as `mc_emcomm`, which owns the database but is not a superuser. PostGIS is not a trusted extension, so `deploy/do/provision.sh` creates both `citext` and `postgis` as the cluster admin (`doadmin`), from the droplet, before the first deploy; the baseline's `CREATE EXTENSION IF NOT EXISTS` then finds them present. A restored cluster needs the same check, which the `stage-database` skill's `cut-over.sh` reports before anything changes. A **new** extension in a future migration must likewise be enabled by an operator as `doadmin` first, unless it is a trusted extension the database owner may create.
- Application-side, `McEmcomm.PostgrexTypes` (`Geo.PostGIS.Extension` plus the Ecto Postgres extensions) is configured on `McEmcomm.Repo` so `geography` values load as `%Geo.Point{}`. Adding a new PostGIS column type usually needs no change there, but new custom Postgres types would.

## What to update alongside a schema change

- **Ecto schema and changeset** for the table, in the owning context. Fields set programmatically (e.g. `user_id`) must not be in `cast/3`.
- **Code ordering:** in the expand deploy, old code must keep working (it must not select or require the new columns); the code that uses the schema ships with or after the expand migration, and the contract migration ships only after no running code depends on what it removes.
- **`priv/repo/seeds.exs`** (idempotent) if dev data should cover the new shape.
- **Test fixtures** in `test/support` and tests; the Sandbox-backed suite migrates the database automatically.
- **`SPEC.md` §7**, only when a rule changes. It does not list columns or indexes. Keep existing section numbers stable, since migrations and code cite them.
- **`test/mc_emcomm/schema_contract_test.exs`** when a foreign key does not simply delete with its parent, or a point becomes searchable by distance; it fails until its lists agree with the database.
- **`CONTRIBUTING.md` / `DEPLOY.md`** when the policy or prerequisites change, the `write-migration` or `stage-database` skill when the steps change, and a `McEmcomm.Release` function when a data fix must be run by an operator.
- **Migration header comment** recording the SPEC section, why it is expand-safe, and whether a contract step is planned.
- Finish with `mix precommit` (and `mix prepush` for the full CI mirror).

## Pitfalls

- Combining a column rename or drop with the code that stops using it breaks the still-running old release between the migration and the restart (and after any rollback); split it into expand and contract.
- An index created without `concurrently: true` on a live table blocks writes while it builds; with `concurrently: true` but without `@disable_ddl_transaction true` Postgres refuses the statement.
- Running `mix ecto.migrate` on a production machine bypasses the release path that `deploy.sh` runs exactly once per deploy, before the restart.
- Resetting the `mc_emcomm` password cuts the running app off from the database until `DATABASE_URL` is updated and `app` restarted; the `rotate-stage-secrets` skill does both in one run.
