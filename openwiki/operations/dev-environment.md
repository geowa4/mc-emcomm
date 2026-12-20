---
type: operations guide
title: Local and Cloud Dev Environment
description: How to stand up the mc_emcomm development environment locally (mise, podman PostGIS and S3Mock, mix dev.server, idempotent seeds, mix sync) or in a Sprite cloud VM via the dev/ mix tasks (separate from the manually deployed stage Sprite).
tags: [dev-environment, podman, mise, sprites, seeds, mix-tasks, postgis, s3mock]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-20T22:36:13.717Z
sources:
  - id: openwiki-source-91b4cf076019f5e7fc6dbce5
    resource: repo://config/dev.exs
  - id: openwiki-source-228fa6c63c58ce25d80cf36a
    resource: repo://dev/mix/podman.ex
  - id: openwiki-source-58b19ac70e84dd3482be6a7b
    resource: repo://dev/mix/sprite.ex
  - id: openwiki-source-c7dd6d30edf660319c1518db
    resource: repo://dev/mix/tasks/dev.server.ex
  - id: openwiki-source-8b5d8051011208ead29ad9f3
    resource: repo://dev/mix/tasks/podman.down.ex
  - id: openwiki-source-e139db8203ceee9ec8b6439f
    resource: repo://dev/mix/tasks/podman.up.ex
  - id: openwiki-source-a11fb109ee0c1090b5bce962
    resource: repo://dev/mix/tasks/sprite.connect.ex
  - id: openwiki-source-3beb68277fcec04d1f3ae758
    resource: repo://dev/mix/tasks/sprite.down.ex
  - id: openwiki-source-ac301a8bfaf0bdb5a00590f0
    resource: repo://dev/mix/tasks/sprite.sync.ex
  - id: openwiki-source-924f22a5d95959a705231856
    resource: repo://dev/mix/tasks/sprite.up.ex
  - id: openwiki-source-59359380d2ba9c2c0874cdca
    resource: repo://dev/mix/tasks/sync.ex
  - id: openwiki-source-72b5d686f860ea86c8592080
    resource: repo://mise.toml
  - id: openwiki-source-19fbc20699a8fb92055ed928
    resource: repo://mix.exs
  - id: openwiki-source-dd5be40e8a7ee0b8660334b5
    resource: repo://priv/repo/seeds.exs
generated: { by: "claude-code", at: "2026-12-20T22:36:13.717Z" }
---

# Local and Cloud Dev Environment

This page covers how a contributor gets a working copy of the app running: the pinned toolchain, the two container dependencies, the one-command `mix dev.server`, the seed data, and the Sprites cloud-VM alternative. Production configuration is covered in [Deployment and Configuration](deployment-and-configuration.md), the first-run path in [Quickstart](../quickstart.md), and test tooling in [Test Strategy](../testing/test-strategy.md).

## Toolchain

`mise.toml` pins Erlang `29.2` and Elixir `1.20.5-otp-29` (plus the `cloudflare-cf` CLI at `latest`); `mise install` provisions them. CI, the Dockerfile and the stage provisioning script use the same versions ([mise.toml](../../mise.toml)). `mix setup` runs `deps.get`, `ecto.setup` (create, migrate, `run priv/repo/seeds.exs`), `assets.setup` and `assets.build` ([mix.exs](../../mix.exs)). It needs the containers running first, because `ecto.setup` talks to the database.

## Dev-only tooling in `dev/`

The `dev/` directory holds the Mix tasks in this page (`podman.*`, `dev.server`, `sync`, `sprite.*`) plus shared helper modules `Mix.Podman` and `Mix.Sprite`. `mix.exs` adds `dev` to `elixirc_paths` only for `:dev` and `:test`, so none of it is compiled into a release. The `sprites` SDK dependency is likewise `only: [:dev, :test]`. The coverage config excludes these modules from the 90% threshold because they can only be exercised against a real podman or a real sprite ([mix.exs](../../mix.exs)).

## Containers (`mix podman.up` / `mix podman.down`)

The app cannot run on plain Postgres: the first migration creates the `postgis` extension and the app stores `geography(Point,4326)` columns and geofence-matches with `ST_DWithin`/`ST_Distance` ([CONTRIBUTING.md](../../CONTRIBUTING.md)). `mix podman.up` therefore runs two containers, defined in `Mix.Podman` and `Mix.Tasks.Podman.Up`:

| Container | Image | Details |
|---|---|---|
| `mc-emcomm-pg` | `postgis/postgis:17-3.6-alpine` | `postgres`/`postgres` on `localhost:5432`, data in volume `mc-emcomm-pgdata`, pinned `--platform linux/amd64` (no arm64 image; emulated on Apple Silicon) |
| `mc-emcomm-s3` | `adobe/s3mock` | port `9090`, bucket `mc-emcomm-dev` pre-created through `COM_ADOBE_TESTING_S3MOCK_STORE_INITIAL_BUCKETS` |

Behaviour of `podman.up`:

- It raises if `podman` is not on `PATH`.
- Per container it is idempotent: already running is left alone, existing but stopped is started, otherwise it is created with `podman run -d`.
- It then blocks up to 60 one-second attempts for readiness. Postgres is probed with `pg_isready` over TCP (`-h 127.0.0.1`), not the unix socket, because the image's first-run init briefly runs a socket-only server that would give a false positive. S3Mock is probed with a TCP connect to port 9090.

`mix podman.down` force-removes both containers and deletes the `mc-emcomm-pgdata` volume, which **destroys the local database**. S3Mock's store lives in the container tmpdir and disappears with it. Pulled images are kept.

If a host Postgres already holds 5432, run the container on another port by hand and `export PGPORT`; `config/dev.exs` reads `PGPORT` (default 5432) for the repo port ([config/dev.exs](../../config/dev.exs)).

## Dev configuration (`config/dev.exs`)

- Repo: user/password `postgres`, host `localhost`, database `mc_emcomm_dev`, pool size 10.
- Endpoint: binds loopback `127.0.0.1` only, code reloader and debug errors on, `check_origin: false`, esbuild and tailwind watchers.
- `dev_routes: true` enables the LiveDashboard (`/dev/dashboard`, login required) and mailbox preview (`/dev/mailbox`). The mailer uses `Swoosh.Adapters.Local`, so no email leaves the machine.
- Storage: `s3_bucket` comes from `BUCKET_NAME` (default `mc-emcomm-dev`). Upload presigning raises unless `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_ENDPOINT_URL_S3`, and `BUCKET_NAME` are set; browsing everything else works without them.

S3Mock covers the presigned POST, GET, and DELETE operations the app uses with path-style URLs. It does not validate signatures and does not enforce POST policy conditions, so an upload over the `content-length-range` cap is accepted locally where real Tigris would reject it with 400. Tests never reach storage: `McEmcomm.Storage` dispatches to `McEmcomm.StorageMock` in test.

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

## Sprites: cloud dev VM

A [Sprite](https://sprites.dev) is a Linux VM that can hold a complete dev copy of the app. This developer Sprite is distinct from the stage Sprite, which is provisioned and deployed by the scripts in `deploy/sprite/` (see [Deployment and Configuration](deployment-and-configuration.md)). The `mix sprite.*` tasks drive it through the `sprites-ex` SDK. They need an API token in `SPRITES_TOKEN` (the `org/org-id/token-id/token-value` form from sprites.dev/account, not a Fly CLI `FlyV1` token; a 401 produces an explicit error), plus the `sprite` CLI for interactive sessions and `gh` for deploy keys. The sprite name defaults to the repository name from the git `origin` URL, overridable with `--name` ([dev/mix/sprite.ex](../../dev/mix/sprite.ex)).

Containers do not work inside a sprite (rootless podman is blocked from `/dev/fuse` and `/dev/net/tun`, rootful has unreliable cgroup delegation), so the same dependencies run as native Sprite services:

| Service | What runs | Notes |
|---|---|---|
| `postgres` | PGDG apt PostgreSQL 17 + PostGIS 3 | `postgres`/`postgres` on 5432; `pg_hba.conf` gets an all-host scram rule because `localhost` can resolve to IPv6; runs only under the service manager |
| `s3mock` | S3Mock `4.11.0` standalone jar (SHA-256 verified) with `java` | port 9090, bucket `mc-emcomm-dev`, persistent store under `~/.local/share/s3mock` that survives restarts and checkpoint restores |
| `phoenix` | `mix phx.server` in `/home/sprite/<repo>` | `AWS_*`/`BUCKET_NAME` pointed at S3Mock, `--needs postgres,s3mock`, HTTP port 4000 routed to the sprite URL |

### Task reference

- `mix sprite.up [--name] [--ssh-key PATH] [--no-checkpoint]` — validates local inputs first (origin URL, SSH key source, Elixir version parsed from `mise.toml`, current branch), then: ensure sprite, install apt packages, Postgres, S3Mock, Elixir via `elixir-version`, SSH key, git identity, clone the current branch, `mix setup`, create the `phoenix` service, and take a checkpoint `mix sprite.up: app running`. GitHub access is a per-sprite write-enabled deploy key generated in the sprite and registered with `gh` (title `sprite <name>`), or `--ssh-key PATH` copies a passphrase-less key (mandatory for non-GitHub remotes).
- `mix sprite.connect [-- COMMAND]` — hands the real terminal to `sprite exec --tty` in the repo directory (default `bash -l`; Ctrl-\ detaches), then offers a checkpoint. Claude Code is preinstalled but not logged in (`mix sprite.connect -- claude`, then `/login`).
- `mix sprite.sync [--no-checkpoint]` — in-sprite equivalent of `mix sync`. It requires a clean working tree, aborts a conflicting rebase (leaving the branch unchanged), and if the head did not move does nothing. Otherwise, when `phoenix` is running it stops the service, runs `mix deps.get`, `assets.setup`, `compile`, `ecto.migrate`, restarts it and waits for `/healthz/ready` (5 minute timeout), then takes a checkpoint named after the new commit.
- `mix sprite.stop` — stops the services (the sprite pauses on its own when idle); `mix sprite.up` brings them back.
- `mix sprite.down [--yes]` — destroys the sprite and its checkpoints, then removes the deploy key from GitHub on a best-effort basis. Destroying a sprite any other way leaves the key on GitHub.
- `mix sprite.checkpoint create [--comment]|list|restore ID` — checkpoints capture the filesystem only; restore restarts the environment and services come back from their definitions.

### Design properties and gotchas

- **Idempotent and resumable.** Each provisioning step checks current state first, so re-running `sprite.up` resumes after a failure or restarts services. Checkpoints are deduplicated by comment.
- **Services are created, never redefined.** `ensure_service!` creates a missing service, starts a non-running one, and leaves a running one alone. A sprite created before the `s3mock` service existed keeps an old `phoenix` definition lacking the storage environment; fix it with `sprite-env services delete phoenix` from a console and re-run `mix sprite.up`, or recreate the sprite.
- **`mix setup` runs once.** After the first build, the running `phoenix` service owns `_build` and port 4000, so later dependency changes are applied by running `mix setup` from a console.
- **Remote scripts run under non-login `bash -c`** because a login shell's `~/.bash_logout` fails without a tty and would turn `exit 0` into status 1 under `set -e`. Long steps stream output with a 15 minute idle timeout; short commands default to 2 minutes.
- **Version drift from local.** `sprite.up` installs only the Elixir version parsed from `mise.toml` (via `elixir-version`) and prints the OTP release of the sprite's own Erlang build; it does not install the pinned Erlang. CONTRIBUTING.md § Sprites says the sprite runs exactly Erlang/OTP 29.2, so check the printed OTP line if that matters. Postgres comes from apt rather than the container image (same major 17). S3Mock limits apply there too.
- **Access.** The sprite URL is visible to org members only until `sprite url update --auth public -s NAME`. Debug with `sprite-env services list` and `tail -f /.sprite/logs/services/phoenix.log`.
