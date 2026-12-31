---
type: operations guide
title: Local Dev Environment
description: How to stand up the mc_emcomm development environment locally (mise, podman PostGIS and S3Mock, mix dev.server, idempotent seeds, mix sync), what the dev-only dev/ Mix tasks are, and the mise tasks that update and export the OpenWiki.
tags: [dev-environment, podman, mise, seeds, mix-tasks, postgis, s3mock, openwiki]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-31T20:05:15.603Z
sources:
  - id: openwiki-source-185164adffab5f1ba5c1f5d8
    resource: repo://.claude/skills/run-dev-app/scripts/second-server.sh
  - id: openwiki-source-3d9b0081bb51569afa2e1376
    resource: repo://.claude/skills/run-dev-app/SKILL.md
  - id: openwiki-source-6d4b4e707b8d60b6ccfa3425
    resource: repo://.github/workflows/openwiki-update.yml
  - id: openwiki-source-ea70eb6c045047448e446296
    resource: repo://.gitignore
  - id: openwiki-source-91b4cf076019f5e7fc6dbce5
    resource: repo://config/dev.exs
  - id: openwiki-source-f317ee207e1653d2033c81a4
    resource: repo://CONTRIBUTING.md
  - id: openwiki-source-c3724d9f0b166a3da716cd2e
    resource: repo://deploy/do/bootstrap.sh
  - id: openwiki-source-2a2101abb0d68047b8e73cb5
    resource: repo://deploy/do/deploy.sh
  - id: openwiki-source-228fa6c63c58ce25d80cf36a
    resource: repo://dev/mix/podman.ex
  - id: openwiki-source-c7dd6d30edf660319c1518db
    resource: repo://dev/mix/tasks/dev.server.ex
  - id: openwiki-source-8b5d8051011208ead29ad9f3
    resource: repo://dev/mix/tasks/podman.down.ex
  - id: openwiki-source-e139db8203ceee9ec8b6439f
    resource: repo://dev/mix/tasks/podman.up.ex
  - id: openwiki-source-59359380d2ba9c2c0874cdca
    resource: repo://dev/mix/tasks/sync.ex
  - id: openwiki-source-c440261b7012131fce595b92
    resource: repo://lib/mc_emcomm_web/router.ex
  - id: openwiki-source-72b5d686f860ea86c8592080
    resource: repo://mise.toml
  - id: openwiki-source-19fbc20699a8fb92055ed928
    resource: repo://mix.exs
  - id: openwiki-source-dd5be40e8a7ee0b8660334b5
    resource: repo://priv/repo/seeds.exs
  - id: openwiki-source-0431c65242fddae40dab270e
    resource: repo://tools/openwiki/package.json
generated: { by: "claude-code", at: "2026-12-31T20:05:15.603Z" }
---

# Local Dev Environment

This page covers how a contributor gets a working copy of the app running: the pinned toolchain, the two container dependencies, the one-command `mix dev.server`, and the seed data. Production configuration is covered in [Deployment and Configuration](deployment-and-configuration.md), the first-run path in [Quickstart](../quickstart.md), and test tooling in [Test Strategy](../testing/test-strategy.md).

## Toolchain

`mise.toml` pins Erlang `29.2.1` and Elixir `1.20.5-otp-29`, plus the `cloudflare-cf` and `doctl` CLIs at `latest` (`doctl` is only needed by operators running the DigitalOcean deploy scripts) and Node `26.15.1`; `mise install` provisions them. Node is used only to run the OpenWiki tasks (see [OpenWiki tasks](#openwiki-tasks)); the app itself has no Node toolchain. CI (`.github/workflows/ci.yml`, which does not read `mise.toml`) and the stage bootstrap and deploy scripts (`deploy/do/bootstrap.sh`, `deploy/do/deploy.sh`) pin the same versions separately ([mise.toml](../../mise.toml)); there is no Dockerfile. `mix setup` runs `deps.get`, `ecto.setup` (create, migrate, `run priv/repo/seeds.exs`), `assets.setup` and `assets.build` ([mix.exs](../../mix.exs)). It needs the containers running first, because `ecto.setup` talks to the database.

## Dev-only tooling in `dev/`

The `dev/` directory holds the Mix tasks in this page (`podman.*`, `dev.server`, `sync`) plus the shared helper module `Mix.Podman`. `mix.exs` adds `dev` to `elixirc_paths` only for `:dev` and `:test`, so none of it is compiled into a release. The coverage config excludes the podman and `dev.server` modules from the 90% threshold because they can only be exercised against a real podman; `mix sync` is covered by `test/mix/tasks/sync_test.exs` ([mix.exs](../../mix.exs)).

## Containers (`mix podman.up` / `mix podman.down`)

The app cannot run on plain Postgres: the first migration creates the `postgis` extension and the app stores `geography(Point,4326)` columns and geofence-matches with `ST_DWithin`/`ST_Distance` ([CONTRIBUTING.md](../../CONTRIBUTING.md)). `mix podman.up` therefore runs two containers, defined in `Mix.Podman` and `Mix.Tasks.Podman.Up`:

| Container | Image | Details |
|---|---|---|
| `mc-emcomm-pg` | `postgis/postgis:18-3.7-alpine` | `postgres`/`postgres` on `localhost:5432`, data in volume `mc-emcomm-pgdata` mounted at `/var/lib/postgresql` (PostgreSQL 18 images keep data in a versioned subdirectory), pinned `--platform linux/amd64` (no arm64 image; emulated on Apple Silicon) |
| `mc-emcomm-s3` | `adobe/s3mock` | port `9090`, bucket `mc-emcomm-dev` pre-created through `COM_ADOBE_TESTING_S3MOCK_STORE_INITIAL_BUCKETS` |

Behaviour of `podman.up`:

- It raises if `podman` is not on `PATH`.
- Per container it is idempotent: already running is left alone, existing but stopped is started, otherwise it is created with `podman run -d`.
- A volume left from an older PostgreSQL major will not start under 18, and databases created before the migration history was collapsed into one baseline are not upgraded in place: recreate them with `mix podman.down`, `mix podman.up` and `mix ecto.setup` (this deletes the local database).
- It then blocks up to 60 one-second attempts for readiness. Postgres is probed with `pg_isready` over TCP (`-h 127.0.0.1`), not the unix socket, because the image's first-run init briefly runs a socket-only server that would give a false positive. S3Mock is probed with a TCP connect to port 9090.

`mix podman.down` force-removes both containers and deletes the `mc-emcomm-pgdata` volume, which **destroys the local database**. S3Mock's store lives in the container tmpdir and disappears with it. Pulled images are kept.

If a host Postgres already holds 5432, run the container on another port by hand and `export PGPORT`; `config/dev.exs` reads `PGPORT` (default 5432) for the repo port ([config/dev.exs](../../config/dev.exs)).

## Dev configuration (`config/dev.exs`)

- Repo: user/password `postgres`, host `localhost`, database `mc_emcomm_dev`, pool size 10.
- Endpoint: binds loopback `127.0.0.1` only, code reloader and debug errors on, `check_origin: false`, esbuild and tailwind watchers.
- `dev_routes: true` enables the mailbox preview (`/dev/mailbox`). LiveDashboard (`/dev/dashboard`) does not depend on it: it is mounted in every environment and requires an administrator login, such as the seeded admin. The mailer uses `Swoosh.Adapters.Local`, so no email leaves the machine.
- Storage: `s3_bucket` comes from `BUCKET_NAME` (default `mc-emcomm-dev`). Upload presigning raises unless `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY` are set; without `AWS_ENDPOINT_URL_S3` the URLs point at AWS. Browsing everything else works without any of them.

S3Mock covers the presigned POST, GET, and DELETE operations the app uses with path-style URLs. It does not validate signatures and does not enforce POST policy conditions, so an upload over the `content-length-range` cap is accepted locally where a real S3 bucket (DigitalOcean Spaces on stage) would reject it with 400. Tests never reach storage: `McEmcomm.Storage` dispatches to `McEmcomm.StorageMock` in test.

## One command: `mix dev.server`

`Mix.Tasks.Dev.Server` is the normal way to start the day. It assumes `mix setup` was already run once (deps and asset toolchain installed). Steps, in order:

```mermaid
flowchart TD
    A["mix podman.up"] --> B["default S3Mock env vars"]
    B --> C["ecto.create and ecto.migrate"]
    C --> F["mix phx.server"]
    F --> G["run priv/repo/seeds.exs"]
```

Order of steps in `mix dev.server`; seeding happens after the server is up.

Key mechanics:

- **S3Mock env defaults** are set before anything evaluates `config/runtime.exs`, which mirrors `AWS_ENDPOINT_URL_S3` into the Content-Security-Policy. Only variables not already exported are defaulted (`AWS_ACCESS_KEY_ID`/`AWS_SECRET_ACCESS_KEY` = `s3mock`, `AWS_REGION` = `us-east-1`, `AWS_ENDPOINT_URL_S3` = `http://localhost:9090`, `BUCKET_NAME` = `mc-emcomm-dev`), so exporting your own values points the server at a real bucket.
- **Seeding** runs via `Code.eval_file("priv/repo/seeds.exs")` after `phx.server` returns (the server is then serving; `--no-halt` keeps the VM alive).

Every step is idempotent.

## Seed data

`priv/repo/seeds.exs` is idempotent and dev-only (nothing in the deploy path runs it). It runs as part of `mix ecto.setup` (so `mix setup`) and `mix dev.server`; run it alone with `mix run priv/repo/seeds.exs` when no server is running. Beside a running server that command fails, because it starts the whole app and the metrics port 9091 is taken; evaluate the file inside the server instead (see the `run-dev-app` skill). Each record is looked up first (users by email, members by user, positions, courses, certifications, default locations and assets by name, operations by title; frequencies are seeded only into an empty list) and only created when missing, so re-runs never duplicate or reset existing rows. The one exception is the capabilities catalog, whose descriptions are overwritten on every run. Shape of the data:

- **Accounts**: an admin `admin@monroecountyemcomm.org` (member "Alex Rivera", call sign `W2ADM`, `is_admin`, holds Director-at-Large 3, with one fictional emergency contact so the admin members page has data) plus nine members: president, vice-president (who also holds Emergency Coordinator), secretary, treasurer, Director-at-Large 1 and 2, two plain members (`member2` is out of county, west of Batavia), and `pending@...`, left in `pending` status with no QTH point. Emails follow the pattern `president@`, `vice-president@`, `secretary@`, `treasurer@`, `director1@`, `director2@`, `member1@`, `member2@monroecountyemcomm.org`. Every account is created through `Accounts.register_user`, given the shared password `seed-password-12345` and marked confirmed; the other eight members are moved to `approved` through `Members.transition_status` with the admin as actor. All people are fictional analogues that mirror the real roster's shape. Real people are entered through the admin UI, never seeded.
- **Positions**: the `positions` table ships empty in production, so the seeds are what create the nine-seat catalog with sort orders 1-9 (President, Vice-President, Secretary, Treasurer, Emergency Coordinator, Assistant Emergency Coordinator, Director-at-Large 1-3). Only the Secretary is flagged `notify_on_new_member`, so a new registration in dev shows an email in `/dev/mailbox`. Assistant Emergency Coordinator is deliberately left vacant to exercise the public About page's "Vacant" rendering.
- **QTH points**: fictional `Geo.Point` (SRID 4326) locations around Monroe County for the admin and every member except the pending one.
- **Catalogs**: three capabilities (2m/70cm HT, APRS, HF voice), five courses (AUXCOMM and FEMA IS-100/200/700/800), and certifications AUXC (prerequisite AUXCOMM course), COML and COMT, all requiring a task book.
- **Operations**: "Spring Field Day Drill" (one unnamed location with a 500 m geofence, `members` visibility, starts 7 days out, 4 hours long) and "County-Wide Simulated Emergency Test" (`public`, three named locations, EOC, Cobbs Hill Repeater Site and West Irondequoit Shelter, with 200-300 m geofence radii, starts 30 days out, 6 hours long). Both are created by the admin.
- **Default locations**: four quadrant rally points NW, NE, SW, SE, positioned 1-4.
- **Assets**: three sample assets (Field Go-Kit #1, Repeater Trailer, APRS Tracker Unit).

- **Frequencies**: seven entries for the ICS 217A list, from HF and fictional 2 m and 70 cm repeaters to the public simplex, mesh, GMRS and NOAA weather channels. See [Frequencies and Radio Plans](../concepts/frequencies-and-radio-plans.md).

The seeds create no sightings, nets, documents or member training records. The script ends by printing the admin login and member count (ten, including the admin). The same accounts are used to try the local `/mcp` connector, with the `test-mcp-connector` skill.

## Day-to-day commands

| Task | Command |
|---|---|
| Reset DB | `mix ecto.reset` (drop, then `ecto.setup`; deletes local data, and fails while a server holds connections) |
| Run app by hand | `mix phx.server` or `iex -S mix phx.server` |
| Quality gate | `mix precommit`; full CI mirror `mix prepush` |
| Git hooks | `git config core.hooksPath .githooks` |
| Rebase onto trunk | `mix sync` |

`mix sync` (dev/test only) runs `git fetch --prune origin`, refreshes `origin/HEAD` with `remote set-head --auto`, then `git rebase --no-autostash` onto it. It refuses a detached HEAD, fails if uncommitted changes block git, and on conflicts leaves the rebase in progress for you to resolve, then fails. `mix prepush` re-execs under a raised open-files limit when the shell's soft limit is below 10,240 (macOS defaults to 256), because the combined run otherwise hits `:emfile` ([mix.exs](../../mix.exs)).

### Beside a running server

The `run-dev-app` skill (`.claude/skills/run-dev-app/SKILL.md`; see [Agent Skills](../workflows/agent-skills.md)) covers what an agent does while the developer's own server occupies port 4000:

- **Second server.** `scripts/second-server.sh [PORT]` (default 4001) also picks a free metrics port, because the metrics listener is fixed at 9091 in development and setting only `PORT` collides. It starts no asset watchers and no APRS client. Both servers share one database, but live updates do not cross between them.
- **Login and browser checks** as a seeded account, for behaviour that LiveView tests cannot reach (JavaScript hooks, uploads, maps).
- **Re-seeding and resetting** while a server runs. A reset deletes local data, so the skill allows it only on request; the running server must then restart its Repo, because it still holds type ids from the old database.

There is no cloud dev VM any more: the `mix sprite.*` tasks, the `sprites` SDK dependency and CONTRIBUTING.md § Sprites were removed when the stage moved to DigitalOcean. Development happens locally with the setup above.

## OpenWiki tasks

The wiki in `openwiki/` is generated, and the CLI that generates it lives outside the app in `tools/openwiki`. Its `package.json` pins `openwiki` `0.11.0` (alongside `jsdom` and `mermaid`) and a lockfile sits next to it; the directory's `node_modules` is git-ignored ([.gitignore](../../.gitignore)). Three mise tasks wrap it ([mise.toml](../../mise.toml), [CONTRIBUTING.md](../../CONTRIBUTING.md) § OpenWiki):

| Task | What it does |
|---|---|
| `mise run openwiki:install` | `npm ci --no-audit --no-fund` in `tools/openwiki`; skipped when `package.json`/`package-lock.json` are unchanged and `node_modules` exists. |
| `mise run openwiki:update` | Depends on install, then runs `openwiki code --update --print` to update `openwiki/`. Needs a configured model provider. |
| `mise run openwiki:export` | Depends on install, then runs `openwiki visualize openwiki --export docs` to build the published static site in `docs/`, touches `docs/.nojekyll` so files are served without a Jekyll build, and restores the committed `docs/graph.json` when only its `generatedAt` stamp differs, so quiet days produce no commit. |

The `OpenWiki Update` workflow ([openwiki-update.yml](../../.github/workflows/openwiki-update.yml)) runs these same tasks, installing only Node through mise and disabling mise's auto-install so Erlang is not fetched, so local and CI runs use the same OpenWiki version; see [CI and Deploy Pipeline](ci-and-deploy-pipeline.md). To change the version, run `npm install --save-exact openwiki@X.Y.Z` in `tools/openwiki` and commit both `package.json` and the lockfile. A coding agent's own OpenWiki plugin is installed separately and should be pinned to the same version (for example `pi install npm:openwiki@X.Y.Z`).
