---
type: workflow
title: Database Schema Changes and Migrations
description: How to change the Postgres schema safely in this Fly blue-green deployment - expand-contract sequencing, concurrent index and CHECK constraint rules, the McEmcomm.Release migrator, PostGIS/citext prerequisites, and which files to update alongside a migration.
tags: [migrations, database, ecto, expand-contract, blue-green, postgis, citext, release, fly, workflow]
verified:
  - by: openwiki/0.9.0
    at: 2026-11-29T19:27:26.390Z
sources:
  - id: openwiki-source-8037e2358a2c4f9b2c722a11
    resource: repo://AGENTS.md
  - id: openwiki-source-0bab16f7cc3ad7df249549d6
    resource: repo://config/config.exs
  - id: openwiki-source-623d21656e31ebf3d3869697
    resource: repo://config/runtime.exs
  - id: openwiki-source-f317ee207e1653d2033c81a4
    resource: repo://CONTRIBUTING.md
  - id: openwiki-source-1a6effb048d19cdd34576d31
    resource: repo://DEPLOY.md
  - id: openwiki-source-50b78d4ee333d20a569d0118
    resource: repo://fly.toml
  - id: openwiki-source-5e796e8ebe1b89cb6dfd1e41
    resource: repo://lib/mc_emcomm/postgrex_types.ex
  - id: openwiki-source-a21487de0348af808875a97c
    resource: repo://lib/mc_emcomm/release.ex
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
  - id: openwiki-source-2949338bbb27e5d4a8437877
    resource: repo://rel/env.sh.eex
  - id: openwiki-source-357f2e9c83f416a33a7423bb
    resource: repo://rel/overlays/bin/migrate
generated: { by: "openwiki/0.9.0", at: "2026-11-29T19:27:26.390Z" }
---

# Database Schema Changes and Migrations

**Before any schema or migration change, read `CONTRIBUTING.md` § Database & migrations.** `AGENTS.md` (§ Database changes) says the same: blue-green deployment makes expand-contract mandatory, and that section defines the sequence, the concurrent-index rules, and the release migrator. This page summarizes and connects those rules to the code; if it disagrees with `CONTRIBUTING.md`, the contributor guide wins.

For the schema itself see [Data Model and Persistence](../architecture/data-model-and-persistence.md); for the deploy pipeline see [Deployment and Configuration](../operations/deployment-and-configuration.md); for the general change process see [Making a Change: Checklist](change-checklist.md).

## Why the rules exist

`fly.toml` sets `[deploy] strategy = "bluegreen"` and `release_command = "/app/bin/migrate"`. During a deploy the migration runs first, against the database the old version is still serving, and then old (blue) and new (green) machines run side by side against that one database until the new version passes `/healthz/ready`. So at every moment either the old code must tolerate the new schema, or the new code must tolerate the old schema. `CONTRIBUTING.md` § Deployment states that this overlap is the reason expand-contract is required.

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
6. **Production runs go through the release.** Migrations run in prod via `McEmcomm.Release.migrate/0` (the Fly release command), never `mix ecto.migrate` on a prod box.

### How the existing migrations apply them

All migrations after the baseline carry a comment headed "Expand step" explaining why they are safe for the overlap, and each states "There is no contract step for this feature". They follow a consistent pattern worth copying:

| Situation | Treatment | Example |
|---|---|---|
| Brand-new table | Indexes built inside the normal transaction, because nothing reads the table during rollout | `create_oauth_tables`, `create_operation_rsvps`, `add_user_emails_and_account_merge` (`users_emails`) |
| New nullable column with no default | Catalog-only change in Postgres (no rewrite), so no `lock_timeout` needed; old code never selects it | `add_totp_to_users`, `add_emergency_contact_to_members` |
| Index on an existing live table | `concurrently: true` with `@disable_ddl_transaction true` and `@disable_migration_lock true` | `add_directory_name_index_to_members` (partial index `WHERE status = 'approved'`), `add_idempotency_key_to_net_checkins` (partial unique index, after adding a nullable column) |
| Deactivating or merging data | Old code must still behave correctly; the account merge deactivates accounts using data the old code already honours, not by the new flag alone | `add_user_emails_and_account_merge` |

Note that the existing migrations contain no `NOT VALID` constraints or explicit `lock_timeout`/`statement_timeout` settings; those rules apply when a change needs them (for example a CHECK constraint on a live table or a rewriting `ALTER`). Also, a concurrent migration that mixes an `alter table` with a concurrent index (as the idempotency-key migration does) runs outside a transaction, so a partial failure can leave the earlier step applied; keep such migrations small and idempotent-friendly.

### Writing a migration

- Generate it with `mix ecto.gen.migration name_using_underscores` (an `AGENTS.md` rule) so the timestamp and formatting conventions apply.
- Put the expand step and any destructive contract step in separate migrations shipped in separate deploys.
- Document in a header comment why the step is safe while old code is still running, as the existing migrations do.
- Locally, `mix ecto.setup` (create, migrate, seed) and `mix ecto.reset` (drop, then setup) exercise migrations. The `test` alias runs `ecto.create --quiet` and `ecto.migrate --quiet` first, so a new migration is applied on the next `mix test`, which needs a PostGIS Postgres running.
- `mix sprite.sync` also runs `mix ecto.migrate` inside a dev sprite; that is a dev VM, not production.

## The release migrator

```mermaid
flowchart TD
    A["fly deploy"] --> B["release_command: /app/bin/migrate"]
    B --> C["rel/overlays/bin/migrate: eval McEmcomm.Release.migrate"]
    C --> D["load_app: start ssl, load app"]
    D --> E["for each repo in ecto_repos"]
    E --> F["Ecto.Migrator.run :up, all: true"]
    F --> G["Blue-green rollout continues"]
```

*Production migration path; a failed migration fails the release command before new machines take traffic.*

- `rel/overlays/bin/migrate` runs `./mc_emcomm eval McEmcomm.Release.migrate` with `set -eu`, and `fly.toml` points `release_command` at it.
- `McEmcomm.Release.migrate/0` ensures `:ssl` is started (many platforms require SSL to the database), loads the app, and for every repo in `:ecto_repos` (only `McEmcomm.Repo`, from `config/config.exs`) runs `Ecto.Migrator.run(repo, :up, all: true)` inside `Ecto.Migrator.with_repo/2`. It pattern-matches `{:ok, _, _}`, so a migration error raises and fails the release.
- `McEmcomm.Release.rollback(repo, version)` runs `:down` to a version. It is an emergency tool: rolling back an expand step is only safe if no running code uses it.
- The same module holds operator commands (`promote_admin/1`, `disable_totp/1`), run with `fly ssh console -C "/app/bin/mc_emcomm eval '...'"`. New operator commands belong there. Migrations only create schema; nothing in the deploy path seeds an admin.
- `McEmcomm.Release` is excluded from coverage in `mix.exs` because it runs outside the SQL sandbox, so there is no unit test for it; verify migrations by running them.
- `rel/env.sh.eex` exports `ECTO_IPV6=true` (plus IPv6 distribution and DNS clustering) only when `FLY_APP_NAME` is set; `config/runtime.exs` reads `ECTO_IPV6` to add `:inet6` to the database socket options. `DATABASE_URL` is a Fly secret.
- Database credentials matter for migrations: on Fly Managed Postgres the role must be `schema_admin`, because a `writer` user cannot `ALTER TABLE` or take the migrator's lock on `schema_migrations` (`DEPLOY.md`, rotating the database credential).

## PostGIS and citext prerequisites

- The baseline migration `20260831000000_create_initial_schema.exs` runs `CREATE EXTENSION IF NOT EXISTS citext` and `CREATE EXTENSION IF NOT EXISTS postgis` (reversal is a no-op). Plain Postgres will not run the app: it stores `geography(Point,4326)` columns (e.g. `members.qth_point`) and geofence-matches with `ST_DWithin`/`ST_Distance`.
- Dev and CI use PostGIS-enabled PostgreSQL 17 (`mix podman.up`; CI uses `postgis/postgis:17-3.5`). The `postgis/postgis` image has no arm64 build, so the podman task pins `linux/amd64`. Sprites install PostgreSQL 17 with PostGIS for the same reason.
- Production on Fly Managed Postgres: the app connects as `schema_admin`, which is not a superuser, and PostGIS is not a trusted extension, so `CREATE EXTENSION postgis` fails with "permission denied" on a fresh database until PostGIS is enabled by hand for the app's database in the cluster dashboard (`DEPLOY.md`). `citext` is trusted and needs nothing. This only affects the first deploy; later migrations rely on the extensions already existing.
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

- Combining a column rename or drop with the code that stops using it breaks the still-running blue machines mid-deploy; split it into expand and contract.
- An index created without `concurrently: true` on a live table blocks writes while it builds; with `concurrently: true` but without `@disable_ddl_transaction true` Postgres refuses the statement.
- Running `mix ecto.migrate` on a production machine bypasses the release path and the release command's guarantee that migration happens once per deploy.
- Deleting the old database user during credential rotation before the old machines are gone breaks readiness; see `DEPLOY.md`.
