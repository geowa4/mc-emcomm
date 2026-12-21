---
type: operations guide
title: Local and Cloud Dev Environment
description: How to stand up the mc_emcomm development environment locally (mise, podman PostGIS and S3Mock, mix dev.server, idempotent seeds, mix sync), and what the dev-only dev/ Mix tasks are.
tags: [dev-environment, podman, mise, seeds, mix-tasks, postgis, s3mock]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-21T01:15:08.455Z
sources:
  - id: openwiki-source-164e2da859b5277df81c7d94
    resource: repo://.github/workflows/ci.yml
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
  - id: openwiki-source-72b5d686f860ea86c8592080
    resource: repo://mise.toml
  - id: openwiki-source-19fbc20699a8fb92055ed928
    resource: repo://mix.exs
  - id: openwiki-source-dd5be40e8a7ee0b8660334b5
    resource: repo://priv/repo/seeds.exs
generated: { by: "claude-code", at: "2026-12-21T01:15:08.455Z" }
---

# Local Dev Environment

This page covers how a contributor gets a working copy of the app running: the pinned toolchain, the two container dependencies, the one-command `mix dev.server`, and the seed data. Production configuration is covered in [Deployment and Configuration](deployment-and-configuration.md), the first-run path in [Quickstart](../quickstart.md), and test tooling in [Test Strategy](../testing/test-strategy.md).

## Toolchain

`mise.toml` pins Erlang `29.2` and Elixir `1.20.5-otp-29`, plus the `cloudflare-cf` and `doctl` CLIs at `latest` (`doctl` is only needed by operators running the DigitalOcean deploy scripts); `mise install` provisions them. CI (`.github/workflows/ci.yml`, which does not read `mise.toml`) and the stage bootstrap and deploy scripts (`deploy/do/bootstrap.sh`, `deploy/do/deploy.sh`) pin the same versions separately ([mise.toml](../../mise.toml)); there is no Dockerfile. `mix setup` runs `deps.get`, `ecto.setup` (create, migrate, `run priv/repo/seeds.exs`), `assets.setup` and `assets.build` ([mix.exs](../../mix.exs)). It needs the containers running first, because `ecto.setup` talks to the database.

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
- `dev_routes: true` enables the LiveDashboard (`/dev/dashboard`, login required) and mailbox preview (`/dev/mailbox`). The mailer uses `Swoosh.Adapters.Local`, so no email leaves the machine.
- Storage: `s3_bucket` comes from `BUCKET_NAME` (default `mc-emcomm-dev`). Upload presigning raises unless `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_ENDPOINT_URL_S3`, and `BUCKET_NAME` are set; browsing everything else works without them.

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

`priv/repo/seeds.exs` is idempotent (every record is looked up by email, name, or title before creation; some catalog rows are updated in place) and also runs as part of `mix ecto.setup`. Run it alone with `mix run priv/repo/seeds.exs`. Shape of the data:

- **Accounts**: an admin `admin@monroecountyemcomm.org` (member "Alex Rivera", call sign `W2ADM`, also holds Director-at-Large 3) and members across roles: president, vice-president, secretary, treasurer, two directors, two plain members (one out of county), and one left `pending`. All use the password `seed-password-12345`, are confirmed, and (except the pending one) are approved by the admin. All people are fictional analogues that mirror the real roster's shape (including one person holding Vice-President and Emergency Coordinator). Real people are entered through the admin UI, never seeded.
- **Positions**: nine positions with sort order; the Secretary is flagged `notify_on_new_member`, so a seeded registration shows an email in `/dev/mailbox`. Assistant Emergency Coordinator is deliberately vacant to exercise the public About page's "Vacant" rendering.
- **QTH points**: fictional `Geo.Point` (SRID 4326) locations around Monroe County for members.
- **Catalogs**: three capabilities, five courses (AUXCOMM and FEMA IS-100/200/700/800), and certifications AUXC (prerequisite AUXCOMM course), COML, COMT, all requiring a task book.
- **Operations**: "Spring Field Day Drill" (single location, members-only visibility, 7 days out) and "County-Wide Simulated Emergency Test" (public, three named locations with geofence radii, 30 days out).
- **Default locations**: four quadrant rally points NW, NE, SW, SE.
- **Assets**: three sample assets (Field Go-Kit #1, Repeater Trailer, APRS Tracker Unit).

The script ends by printing the admin login and member count. That login is also what you use to authenticate the MCP Inspector against the local `/mcp` connector (see [CONTRIBUTING.md](../../CONTRIBUTING.md) § MCP connector).

## Day-to-day commands

| Task | Command |
|---|---|
| Reset DB | `mix ecto.reset` (drop, then `ecto.setup`) |
| Run app by hand | `mix phx.server` or `iex -S mix phx.server` |
| Quality gate | `mix precommit`; full CI mirror `mix prepush` |
| Git hooks | `git config core.hooksPath .githooks` |
| Rebase onto trunk | `mix sync` |

`mix sync` (dev/test only) runs `git fetch --prune origin`, refreshes `origin/HEAD` with `remote set-head --auto`, then `git rebase --no-autostash` onto it. It refuses a detached HEAD, fails if uncommitted changes block git, and on conflicts leaves the rebase in progress for you to resolve, then fails. `mix prepush` re-execs under a raised open-files limit when the shell's soft limit is below 10,240 (macOS defaults to 256), because the combined run otherwise hits `:emfile` ([mix.exs](../../mix.exs)).

There is no cloud dev VM any more: the `mix sprite.*` tasks, the `sprites` SDK dependency and CONTRIBUTING.md § Sprites were removed when the stage moved to DigitalOcean. Development happens locally with the setup above.
