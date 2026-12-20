---
type: workflow
title: Database Schema Changes and Migrations
description: How to change the Postgres schema safely when old and new code share one database during a deploy - expand-contract sequencing, concurrent index and CHECK constraint rules, the McEmcomm.Release migrator, PostGIS/citext prerequisites, and which files to update alongside a migration.
tags: [migrations, database, ecto, expand-contract, postgis, citext, release, managed-postgres, workflow]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-20T23:50:05.766Z
sources:
  - id: openwiki-source-8037e2358a2c4f9b2c722a11
    resource: repo://AGENTS.md
  - id: openwiki-source-0bab16f7cc3ad7df249549d6
    resource: repo://config/config.exs
  - id: openwiki-source-f317ee207e1653d2033c81a4
    resource: repo://CONTRIBUTING.md
  - id: openwiki-source-1a6effb048d19cdd34576d31
    resource: repo://DEPLOY.md
  - id: openwiki-source-2a2101abb0d68047b8e73cb5
    resource: repo://deploy/do/deploy.sh
  - id: openwiki-source-c1cbef47a80b279642e4308b
    resource: repo://deploy/do/provision.sh
  - id: openwiki-source-5e796e8ebe1b89cb6dfd1e41
    resource: repo://lib/mc_emcomm/postgrex_types.ex
  - id: openwiki-source-a21487de0348af808875a97c
    resource: repo://lib/mc_emcomm/release.ex
  - id: openwiki-source-9b18d8cf170ebb0edfb9d94f
    resource: repo://lib/mc_emcomm/sightings/sighting.ex
  - id: openwiki-source-19fbc20699a8fb92055ed928
    resource: repo://mix.exs
  - id: openwiki-source-576ccf87137431d982546b3e
    resource: repo://priv/repo/migrations/20260831000000_create_initial_schema.exs
  - id: openwiki-source-fa9db0a5d1888e15bf42aec5
    resource: repo://priv/repo/migrations/20260903111135_add_totp_to_users.exs
  - id: openwiki-source-8ae365a1feeb69556f2a928d
    resource: repo://priv/repo/migrations/20260905204308_create_oauth_tables.exs
  - id: openwiki-source-1e61685f7cfad244d2114086
    resource: repo://priv/repo/migrations/20260905204309_add_idempotency_key_to_net_checkins.exs
  - id: openwiki-source-c73be43209973aa05cc630a6
    resource: repo://priv/repo/migrations/20260927185812_add_user_emails_and_account_merge.exs
  - id: openwiki-source-6c8e6535f7bb24eab09a3d83
    resource: repo://priv/repo/migrations/20260927203010_add_directory_name_index_to_members.exs
  - id: openwiki-source-e8e7bc06b6ca32c016c55dcc
    resource: repo://priv/repo/migrations/20261129210509_record_user_on_sightings.exs
  - id: openwiki-source-94347462eb46624773a2b695
    resource: repo://priv/repo/migrations/20261129210510_index_sightings_user_id.exs
  - id: openwiki-source-0cb3efff4e22cce0eeb04a69
    resource: repo://priv/repo/migrations/20261130000030_create_operation_routes.exs
  - id: openwiki-source-e6927223de2c28ec0bfbe2c9
    resource: repo://priv/repo/migrations/20261130052333_add_tactical_call_signs.exs
  - id: openwiki-source-357f2e9c83f416a33a7423bb
    resource: repo://rel/overlays/bin/migrate
generated: { by: "claude-code", at: "2026-12-20T23:50:05.766Z" }
---

# Database Schema Changes and Migrations

**Before any schema or migration change, read `CONTRIBUTING.md` § Database & migrations.** `AGENTS.md` (§ Database changes) says the same: blue-green deployment (its term for old and new code sharing one database) makes expand-contract mandatory, and that section defines the sequence, the concurrent-index rules, and the release migrator. This page summarizes and connects those rules to the code; if it disagrees with `CONTRIBUTING.md`, the contributor guide wins.

For the schema itself see [Data Model and Persistence](../architecture/data-model-and-persistence.md); for the deploy pipeline see [Deployment and Configuration](../operations/deployment-and-configuration.md); for the general change process see [Making a Change: Checklist](change-checklist.md).

## Why the rules exist

On the DigitalOcean stage droplet, `deploy/do/deploy.sh` builds the new release, runs `bin/migrate` against the database the old release is still serving, and only then restarts `app.service`. So the old code always runs for a while on the new schema, and a failed restart (or a code rollback by pushing an earlier commit) leaves old code on the new schema indefinitely. `CONTRIBUTING.md` § Deployment adds that old and new code can also run side by side during a rolling restart or with a second instance. At every moment either the old code must tolerate the new schema, or the new code must tolerate the old schema; that overlap is the reason expand-contract is required.

```mermaid
sequenceDiagram
    participant Dev as Contributor
    participant Rel as Release command
    participant DB as Postgres
    participant Blue as Old code
    participant Green as New code
    Dev->>Rel: Deploy N with additive migration
    Rel->>DB: McEmcomm.Release.migrate
    Note over DB,Blue: Old code keeps running on the expanded schema
    Green->>DB: Starts using new columns or tables
    Blue->>DB: Still works, ignores the additions
    Dev->>Rel: Later deploy N+1 with contracting migration
    Rel->>DB: Drop or tighten what no code uses
```

*Expand in one deploy, roll the code out, contract in a later deploy.*

## The rules (from `CONTRIBUTING.md`)

1. **Expand-contract.** Ship an additive migration, roll out the code that uses it, then ship a contracting migration later. Never change schema and dependent code in one step.
2. **Concurrent indexes.** Create indexes on live tables with `concurrently: true`, outside a transaction: set both `@disable_ddl_transaction true` and `@disable_migration_lock true` in the migration module.
3. **CHECK constraints.** Add them `NOT VALID` first, then `VALIDATE CONSTRAINT` in a later migration.
4. **Slow DDL.** Set `lock_timeout` / `statement_timeout` for potentially slow DDL.
5. **Migration lock.** The Ecto default `migration_lock: :table_lock` is kept. `:pg_advisory_lock` is opt-in via `config :mc_emcomm, McEmcomm.Repo, migration_lock: :pg_advisory_lock`; nothing in `config/` sets it today.
6. **Production runs go through the release.** Migrations run in prod via `McEmcomm.Release.migrate/0` (the release command, called by `deploy.sh`), never `mix ecto.migrate` on a prod box.

### How the existing migrations apply them

Almost every migration after the baseline carries a header comment explaining why it is safe for the old/new code overlap (written when deploys were blue-green on Fly), and most state "There is no contract step for this feature". The one deliberate exception is `record_user_on_sightings` (see below). The common pattern worth copying:

| Situation | Treatment | Example |
|---|---|---|
| Brand-new table | Indexes built inside the normal transaction, because nothing reads the table during rollout | `create_oauth_tables`, `create_operation_rsvps`, `add_user_emails_and_account_merge` (`users_emails`), `create_operation_routes`, `add_tactical_call_signs` (`operation_tactical_call_signs`) |
| New nullable column with no default | Catalog-only change in Postgres (no rewrite), so no `lock_timeout` needed; old code never selects it | `add_totp_to_users`, `add_emergency_contact_to_members`, `add_tactical_call_signs` (`net_checkins.tactical_call_sign`, `citext`, deliberately unindexed because lookups are already narrowed by `net_session_id`) |
| Index on an existing live table | `concurrently: true` with `@disable_ddl_transaction true` and `@disable_migration_lock true` | `add_directory_name_index_to_members` (partial index `WHERE status = 'approved'`), `add_idempotency_key_to_net_checkins` (partial unique index, after adding a nullable column), `index_sightings_user_id` |
| Deactivating or merging data | Old code must still behave correctly; the account merge deactivates accounts using data the old code already honours, not by the new flag alone | `add_user_emails_and_account_merge` |

### Recent migrations

- **`record_user_on_sightings`** (`20261129210509`): adds a nullable `sightings.user_id` referencing `users` with `on_delete: :nilify_all`, because the sighting page moved behind login (SPEC.md §9). It stays nullable since older rows have no user and deleting an account keeps its sightings. The same migration removes five columns that the dropped `ua_inspector` user-agent parsing filled: `browser_name`, `browser_version`, `os_name`, `os_version`, `device_type`. The raw `user_agent` column from the baseline is **not** removed; the sighting schema, the `RecordSighting` plug and the privacy scrub still use it.
- **`index_sightings_user_id`** (`20261129210510`): a separate migration that builds `index(:sightings, [:user_id], concurrently: true)` with both disable flags. It backs the foreign key (nilify on account deletion, re-pointing on account merge). Splitting it from the column migration keeps the concurrent index out of the column change's transaction.
- **`create_operation_routes`** (`20261130000030`): expand-only new table for GPX routes (SPEC.md §31). `operation_routes` has `operation_id` and `attachment_id` foreign keys (both `delete_all`, so a route goes when its attachment file is deleted), `name`, `position`, a `geography(MultiLineString,4326)` `path`, `length_m`, and plain indexes on both foreign keys inside the transaction.
- **`add_tactical_call_signs`** (`20261130052333`): expand step for tactical call signs (SPEC.md §7.17, §7.31, §33). It adds a nullable `net_checkins.tactical_call_sign` (`citext`) and a new `operation_tactical_call_signs` table (`operation_id`, `member_id`, `citext` sign) with unique indexes on `[operation_id, member_id]` and on `[operation_id, tactical_call_sign]` (named `operation_tactical_call_signs_sign_index`), so each member has one sign per operation and a sign is unique within an operation, plus an index on `member_id`.

### The sightings migration is not expand-contract

`record_user_on_sightings` adds a column and drops five others in a single release. Its own header says this is not expand-contract: instances of the previous release fail to write sightings until the rollout finishes, because they still write the removed columns. It was accepted only because just the dev site existed when it shipped, and the comment says not to copy the pattern once a production database exists. For a future column removal, stop writing and reading the column in one deploy and drop it in a later one.

Note that the existing migrations contain no `NOT VALID` constraints or explicit `lock_timeout`/`statement_timeout` settings; those rules apply when a change needs them (for example a CHECK constraint on a live table or a rewriting `ALTER`). Also, a concurrent migration that mixes an `alter table` with a concurrent index (as the idempotency-key migration does) runs outside a transaction, so a partial failure can leave the earlier step applied; keep such migrations small and idempotent-friendly (the sightings change avoids this by putting its index in a separate migration).

### Writing a migration

- Generate it with `mix ecto.gen.migration name_using_underscores` (an `AGENTS.md` rule) so the timestamp and formatting conventions apply.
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

*Production migration path; a failed migration makes `deploy.sh` exit before the restart, so the old release keeps serving.*

- `rel/overlays/bin/migrate` runs `./mc_emcomm eval McEmcomm.Release.migrate` with `set -eu`; `deploy.sh` (itself `set -euo pipefail`) calls it from the freshly built release.
- `McEmcomm.Release.migrate/0` ensures `:ssl` is started (many platforms require SSL to the database), loads the app, and for every repo in `:ecto_repos` (only `McEmcomm.Repo`, from `config/config.exs`) runs `Ecto.Migrator.run(repo, :up, all: true)` inside `Ecto.Migrator.with_repo/2`. It pattern-matches `{:ok, _, _}`, so a migration error raises and fails the release.
- `McEmcomm.Release.rollback(repo, version)` runs `:down` to a version. It is an emergency tool: rolling back an expand step is only safe if no running code uses it.
- The same module holds operator commands (`promote_admin/1`, `disable_totp/1`), run on the stage host with `bin/mc_emcomm eval '...'` after loading `/etc/mc-emcomm/app.env` (`DEPLOY.md` § Runbook). New operator commands belong there. Migrations only create schema; nothing in the deploy path seeds an admin.
- `McEmcomm.Release` is excluded from coverage in `mix.exs` because it runs outside the SQL sandbox, so there is no unit test for it; verify migrations by running them.
- `config/runtime.exs` adds `:inet6` to the database socket options only when `ECTO_IPV6` is `true` or `1`. The Fly-only `rel/env.sh.eex` that used to set it is gone, and the stage connects over IPv4 to `localhost`. `DATABASE_URL` lives in `/etc/mc-emcomm/app.env` on the stage host.
- Database credentials matter for migrations: the role must own the tables and be able to `ALTER TABLE` and lock `schema_migrations`. On the stage host the app (and so the migrator) connects as the `postgres` superuser, so this holds. `SPEC.md` §16 still requires a `schema_admin` role for credential rotation, a leftover from the removed managed-Postgres setup.

## PostGIS and citext prerequisites

- The baseline migration `20260831000000_create_initial_schema.exs` runs `CREATE EXTENSION IF NOT EXISTS citext` and `CREATE EXTENSION IF NOT EXISTS postgis` (reversal is a no-op). Plain Postgres will not run the app: it stores `geography(Point,4326)` columns (e.g. `members.qth_point`) and geofence-matches with `ST_DWithin`/`ST_Distance`.
- Dev and CI use PostGIS-enabled PostgreSQL 17 (`mix podman.up`; CI uses `postgis/postgis:17-3.5`). The `postgis/postgis` image has no arm64 build, so the podman task pins `linux/amd64`.
- Stage: the database `mc_emcomm_stage` lives on a DigitalOcean managed PostgreSQL 17 cluster, and the app connects as `mc_emcomm`, which owns the database but is not a superuser. PostGIS is not a trusted extension, so `deploy/do/provision.sh` creates both `citext` and `postgis` as the cluster admin (`doadmin`), from the droplet, before the first deploy; the baseline's `CREATE EXTENSION IF NOT EXISTS` then finds them present. A restored or rebuilt cluster needs the same check (`DEPLOY.md` § Backups and restore). A **new** extension in a future migration must likewise be enabled by an operator as `doadmin` first, unless it is a trusted extension the database owner may create.
- Application-side, `McEmcomm.PostgrexTypes` (`Geo.PostGIS.Extension` plus the Ecto Postgres extensions) is configured on `McEmcomm.Repo` so `geography` values load as `%Geo.Point{}`. Adding a new PostGIS column type usually needs no change there, but new custom Postgres types would.

## What to update alongside a schema change

- **Ecto schema and changeset** for the table, in the owning context. Fields set programmatically (e.g. `user_id`) must not be in `cast/3`.
- **Code ordering:** in the expand deploy, old code must keep working (it must not select or require the new columns); the code that uses the schema ships with or after the expand migration, and the contract migration ships only after no running code depends on what it removes.
- **`priv/repo/seeds.exs`** (idempotent) if dev data should cover the new shape.
- **Test fixtures** in `test/support` and tests; the Sandbox-backed suite migrates the database automatically.
- **`SPEC.md`**, which is normative and cited by section number from migrations and code (for example §7.x data rules); keep existing section numbers stable.
- **`CONTRIBUTING.md` / `DEPLOY.md`** when the migration process, prerequisites or operator steps change, and a `McEmcomm.Release` function plus `DEPLOY.md` runbook entry when a data fix must be run by an operator.
- **Migration header comment** recording the SPEC section, why it is expand-safe, and whether a contract step is planned.
- Finish with `mix precommit` (and `mix prepush` for the full CI mirror).

## Pitfalls

- Combining a column rename or drop with the code that stops using it breaks the still-running old release between the migration and the restart (and after any rollback); split it into expand and contract.
- An index created without `concurrently: true` on a live table blocks writes while it builds; with `concurrently: true` but without `@disable_ddl_transaction true` Postgres refuses the statement.
- Running `mix ecto.migrate` on a production machine bypasses the release path that `deploy.sh` runs exactly once per deploy, before the restart.
- Deleting the old database user during credential rotation before the old machines are gone breaks readiness; see `DEPLOY.md`.
