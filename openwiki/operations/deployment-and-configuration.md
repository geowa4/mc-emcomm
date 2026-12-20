---
type: operations guide
title: Deployment and Configuration
description: How the stage instance is provisioned on a Sprite, delivered by a manual git push to a bare repo whose post-receive hook runs deploy/sprite/deploy.sh (build release, migrate, restart app.service), served through a Cloudflare Tunnel, configured through env vars in config/runtime.exs and /etc/mc-emcomm/app.env, and operated (first admin, 2FA reset, DB password rotation, MCP enablement).
tags: [deployment, sprite, systemd, cloudflare-tunnel, release, runtime-config, runbook, operations]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-20T22:36:13.717Z
sources:
  - id: openwiki-source-715dace563ef484b6e8bd1e2
    resource: repo://.dockerignore
  - id: openwiki-source-623d21656e31ebf3d3869697
    resource: repo://config/runtime.exs
  - id: openwiki-source-fa15ffc6f9454a0d3c49d23a
    resource: repo://config/test.exs
  - id: openwiki-source-1a6effb048d19cdd34576d31
    resource: repo://DEPLOY.md
  - id: openwiki-source-350ce89cd15e58571e522afa
    resource: repo://deploy/sprite/app.service
  - id: openwiki-source-efce0cc6905e271f9667fba7
    resource: repo://deploy/sprite/cloudflared-stage.service
  - id: openwiki-source-a4e36883d05dd1a46ff286dd
    resource: repo://deploy/sprite/deploy.sh
  - id: openwiki-source-0b46acb4867edef7e9e93db4
    resource: repo://deploy/sprite/git-push.sh
  - id: openwiki-source-57036ba12a921b0af8553e12
    resource: repo://deploy/sprite/provision.sh
  - id: openwiki-source-bb1ebe868e35e9e500714501
    resource: repo://Dockerfile
  - id: openwiki-source-a21487de0348af808875a97c
    resource: repo://lib/mc_emcomm/release.ex
  - id: openwiki-source-33d5629953d63ec6ef5e131d
    resource: repo://lib/mc_emcomm/storage.ex
  - id: openwiki-source-da3b2fb04bbdf24e7254f5e9
    resource: repo://lib/mc_emcomm/storage/s3.ex
  - id: openwiki-source-19fbc20699a8fb92055ed928
    resource: repo://mix.exs
  - id: openwiki-source-ea66ac51c429646e988e0451
    resource: repo://rel/overlays/bin/server
generated: { by: "claude-code", at: "2026-12-20T22:36:13.717Z" }
---

# Deployment and Configuration

The stage instance runs at `https://stage.monroecountyemcomm.org` on a [Sprite](https://sprites.dev) (a small Linux VM). The Elixir release is built **on the Sprite itself** from a Git checkout, runs as the systemd unit `app.service`, and is reached only through a Cloudflare Tunnel, so the VM exposes no public inbound port. PostgreSQL 17 with PostGIS runs on the same host. Deploys are **manual only**: nothing deploys on push, on CI success, or on a schedule. The earlier Fly.io deployment (`fly.toml`, `.github/workflows/deploy.yml`, `rel/env.sh.eex`) has been removed, and a repository lint keeps it from coming back (see [CI and Deployment Guards](ci-and-deploy-pipeline.md)).

Everything environment-specific is read at boot from environment variables in `config/runtime.exs`; on the stage host they live in `/etc/mc-emcomm/app.env` (root, `0600`) and are never committed. The operator reference is `DEPLOY.md`; this page explains the moving parts. For probes and metrics see [Observability and Health](observability-and-health.md); for migration authoring see [Database Migrations](../workflows/database-migrations.md); for the developer Sprite (a separate VM managed by `mix sprite.*`) and local setup see [Dev Environment](dev-environment.md).

| Piece | Where it lives |
| --- | --- |
| Provisioning | `deploy/sprite/provision.sh` |
| Git delivery | `deploy/sprite/git-push.sh` (creates the bare repo, installs the post-receive hook) |
| Deploy | `deploy/sprite/deploy.sh`, run as root by the hook |
| App unit | `deploy/sprite/app.service` |
| Tunnel unit | `deploy/sprite/cloudflared-stage.service` |
| Database | PGDG `postgresql.service` (PostgreSQL 17 + PostGIS) |

## Stage deploy flow

```mermaid
flowchart TD
    A["Operator: deploy/sprite/git-push.sh SPRITE ORG REF"] --> B["git push to /home/sprite/mc-emcomm.git, branch DEPLOY_BRANCH (default trunk)"]
    B --> C["post-receive hook: checkout -f into /opt/mc-emcomm"]
    C --> D["sudo env GIT_SHA=new deploy.sh"]
    D --> E["mix deps.get, compile, assets.deploy, release --overwrite"]
    E --> F["bin/migrate (Release.migrate/0)"]
    F -->|fails| X["exit non-zero, app.service not restarted"]
    F -->|succeeds| G["install app.service, daemon-reload, enable, restart"]
```

Caption: a push to the deploy branch builds, migrates, and restarts in place; a failure before the restart leaves the running service alone.

### Provisioning (`provision.sh`)

Run once from the operator machine (needs the `sprite` CLI, logged in). It is idempotent: it creates the Sprite if missing (default name `mc-emcomm-stage`), then, as root over `sprite exec`, installs PostgreSQL 17 and PostGIS from the PGDG apt repository, generates a random `postgres` role password into `/etc/mc-emcomm/postgres-password` (root-only), adds a `scram-sha-256` rule for `127.0.0.1` to `pg_hba.conf`, enables `postgresql.service`, and installs the pinned Erlang and Elixir as mise system installs under `/usr/local/share/mise`, rewriting `/etc/mise/config.toml` to match. The PostGIS packages are needed because the first migration runs `CREATE EXTENSION postgis`; the app connects as the `postgres` superuser, so no manual extension step is required.

**Toolchain pins must agree.** `mise.toml` (Erlang `29.2`, Elixir `1.20.5-otp-29`, used by CI and local dev) and the `ERLANG_VERSION` / `ELIXIR_VERSION` defaults in `provision.sh` must name the same versions. `deploy.sh` also hard-codes those install directories at the front of `PATH`, because a mise shim run from `/opt/mc-emcomm` would read the checkout's `mise.toml` and try to install. A version bump therefore touches `mise.toml`, `provision.sh`, and `deploy.sh` together, followed by a re-run of `provision.sh`.

### Git delivery (`git-push.sh`)

`deploy/sprite/git-push.sh SPRITE ORG [REF]` is the only delivery path. Over SSH to `<sprite>--default--<org>@sprites.dev` it creates the bare repository `/home/sprite/mc-emcomm.git` and `/opt/mc-emcomm`, (re)writes the `post-receive` hook, adds a local remote named `sprite-<sprite>`, and pushes `REF` (default `HEAD`) to `refs/heads/$DEPLOY_BRANCH` (default `trunk`). The branch name is baked into the hook when it is written, so only a push to that branch deploys; other branches are stored without deploying. The hook checks the pushed commit out with `git checkout -f` (as root, `safe.directory='*'`) and runs `deploy.sh` with `GIT_SHA` set to the new commit.

Rollback is the same mechanism: push an earlier commit to the deploy branch (`git push <remote> <sha>:refs/heads/trunk`).

### Deploy (`deploy.sh`)

`deploy.sh` must run as root and is idempotent. In order it:

1. On first run only, writes `/etc/mc-emcomm/app.env` (`0600`) with `MIX_ENV=prod`, `PHX_SERVER=true`, `PHX_HOST=stage.monroecountyemcomm.org`, `PORT=4000`, a `DATABASE_URL` using the provisioned password, a fresh `SECRET_KEY_BASE`, `MC_EMCOMM_QR_BASE_URL` for the same host, and placeholders for `RESEND_API_KEY`, `RESEND_WEBHOOK_SECRET`, `MAIL_FROM`, and `BUCKET_NAME` that must be replaced by hand.
2. Writes `GIT_SHA` into `app.env` on every run (from the hook; `unknown` for a manual run), so `/healthz/version` reports the deployed commit.
3. Sources `app.env` and creates the `mc_emcomm_prod` database if it is missing.
4. Builds in `/opt/mc-emcomm`: `mix deps.get --only prod`, `mix compile` (which generates the colocated CSS/JS that Tailwind needs, so it must come before assets), `mix assets.deploy`, `mix release --overwrite`.
5. Runs `_build/prod/rel/mc_emcomm/bin/migrate` while the previous release is still serving.
6. Installs `app.service`, reloads systemd, enables and restarts the unit.

Because `set -euo pipefail` is on, a failed build or migration exits before step 6 and the old process keeps running; the push output shows the error. Old code meets the new schema between steps 5 and 6, which is why migrations must stay expand-contract compatible (see [Database Migrations](../workflows/database-migrations.md)). The restart itself is an in-place stop/start on one node, not a blue-green handover.

### Systemd units and the tunnel

- `app.service` runs `/opt/mc-emcomm/_build/prod/rel/mc_emcomm/bin/server` as root with `EnvironmentFile=/etc/mc-emcomm/app.env`, `Restart=always`, ordered after `postgresql.service`, enabled at boot. The app must stay up continuously: the health probe, PromEx, the retention scrubber and the APRS client are in-process background workers.
- `cloudflared-stage.service` runs `cloudflared tunnel --no-autoupdate run` with `TUNNEL_TOKEN` from `/etc/cloudflared/stage.env` (root, `0600`, never committed). It is installed once by hand, not by `deploy.sh`.
- The tunnel's public hostname (`stage.monroecountyemcomm.org`, a proxied CNAME to `<tunnel-id>.cfargotunnel.com`) points at `http://localhost:4000`, configured on the tunnel in the Cloudflare dashboard rather than in a local config file. Because `cloudflared` reaches the app over loopback, `McEmcommWeb.ClientIP` trusts its `CF-Connecting-IP` header for the visitor's address (see [Security Hardening](../concepts/security-hardening.md)).
- TLS terminates at Cloudflare; `force_ssl` in `config/prod.exs` relies on `x-forwarded-proto` and excludes `/healthz/live`, `/healthz/ready` and the hosts `localhost`/`127.0.0.1`, so on-host probes work over plain HTTP.

## Build: release and the Dockerfile

The Sprite stage does **not** use the `Dockerfile`; `deploy.sh` builds the release natively, as described above. The `Dockerfile` remains as a container build of the same release and is kept on the same toolchain pins. It is a two-stage build.

- **Builder** (`hexpm/elixir` image, pinned via `ELIXIR_VERSION` / `OTP_VERSION` / `DEBIAN_VERSION` args, `MIX_ENV=prod`): fetches deps, compiles them against `config/config.exs` and `config/prod.exs` only (so config changes recompile deps), then runs `mix assets.setup`, `mix compile`, `mix assets.deploy`, and finally `mix release`. `config/runtime.exs` is copied late, because changing it needs no recompilation.
- **Final** (plain Debian slim, same Debian version as the builder; Debian rather than Alpine to avoid DNS and NIF problems): installs only runtime libs and sets a UTF-8 locale, copies the release, runs as `nobody`, and starts with `CMD ["/app/bin/server"]`.
- `GIT_SHA` is a build arg (`ARG GIT_SHA=unknown`) baked into the image as an env var, since a container build never sees `.git`. `runtime.exs` exposes `GIT_SHA` as `:git_sha` (served at `/healthz/version`) and as the OpenTelemetry `service.version`; a release started without it reports `unknown`.

The build context is trimmed by `.dockerignore`: it drops `.git` (except `.git/HEAD` and `.git/refs`), `_build/`, `deps/`, `test/`, `cover/`, `doc/`, `tmp/`, crash dumps, `/assets/node_modules/`, the generated `priv/static/assets/` and `cache_manifest.json` (all fetched and built inside the image instead), and the `/docs/` static wiki export that GitHub Pages serves.

### Dependencies and release composition (`mix.exs`, `mix.lock`)

- Both build paths run `mix deps.get --only prod`, so the lockfile pins exactly what ships and dev/test-only tooling (credo, dialyxir, mix_audit, sobelow, igniter, usage_rules, tidewave, sprites, mox, phoenix_test and so on) is not fetched. The `dev/` directory (`mix sprite.*`, podman, `dev.server` tasks) is compiled only in `:dev` and `:test` via `elixirc_paths/1`, never into a release.
- Pinned toolchain: Elixir `~> 1.20` in `mix.exs`, with the Dockerfile defaults `ELIXIR_VERSION=1.20.5`, `OTP_VERSION=29.2`, `DEBIAN_VERSION=trixie-20260824-slim`.
- Runtime stack: Phoenix 1.8 / LiveView 1.2 on Bandit, Ecto with Postgrex and `geo`/`geo_postgis`, `req_s3` for the S3-compatible bucket, Swoosh with `req` for Resend, Argon2 and `nimble_totp` for auth, PromEx plus the OpenTelemetry packages and `logger_json` for observability. Assets use the standalone `tailwind` and `esbuild` packages (no Node), with `heroicons` and `daisyui` fetched from GitHub tags as non-compiled sources; `mix assets.deploy` minifies and digests them.
- `releases/0` lists `opentelemetry_exporter: :permanent` and `opentelemetry: :temporary`, so the exporter starts first and outlives the SDK on shutdown. Keep this ordering if the OpenTelemetry deps change.
- After any dependency change run `mix usage_rules.sync` and commit the result; CI fails on drift. `mix audit` (`hex.audit` plus `deps.audit`) checks the lock against advisories; the single acknowledged id in `acknowledged_advisory_ids/0` concerns `gun`, which is reachable only through the dev-only Sprites SDK. See [CI and Deployment Guards](ci-and-deploy-pipeline.md).

Release entrypoints (`rel/overlays/bin`):

| Script | Behaviour |
| --- | --- |
| `bin/server` | `PHX_SERVER=true exec ./mc_emcomm start`; `runtime.exs` only sets `server: true` on the endpoint when `PHX_SERVER` is set. `app.service` runs it. |
| `bin/migrate` | `eval McEmcomm.Release.migrate`, which runs every repo's migrations `:up`. Called by `deploy.sh` before the restart. |

There is no `rel/env.sh.eex` any more: the Fly-only hook that configured IPv6 distribution, `ECTO_IPV6` and `DNS_CLUSTER_QUERY` was removed, so the release runs as a single unclustered node unless those variables are set by hand.

`McEmcomm.Release` (`lib/mc_emcomm/release.ex`) is the Mix-free toolbox inside the release: `migrate/0`, `rollback/2`, and the operator functions `promote_admin/1` and `disable_totp/1` (see [Runbook](#runbook)). It starts `:ssl` and loads the app but does not start the full supervision tree; the operator functions use `Ecto.Migrator.with_repo/2` to start only the Repo.

## Runtime configuration (`config/runtime.exs`)

`runtime.exs` runs for every environment at boot, after compilation, so it is the only place for values that differ per deployment. Prod-only blocks use `System.fetch_env!`/explicit `raise`, so **the release refuses to boot if a required variable is missing**: `DATABASE_URL`, `SECRET_KEY_BASE`, `RESEND_API_KEY`, `MAIL_FROM`, `RESEND_WEBHOOK_SECRET`, `BUCKET_NAME`. Never commit secrets. On the stage host, edit `/etc/mc-emcomm/app.env` and restart with `sprite exec -s mc-emcomm-stage -- sudo systemctl restart app`. The first-run placeholders for Resend, `MAIL_FROM` and `BUCKET_NAME` satisfy the boot check but must be replaced before mail and uploads work.

### Environment variables by integration

| Integration | Variable | Purpose / default |
| --- | --- | --- |
| Core / endpoint | `SECRET_KEY_BASE` (required, secret) | Signs and encrypts cookies; `deploy.sh` generates one on first run. |
| | `PHX_HOST` | Public host: account email links, canonical/Open Graph URLs, `sitemap.xml`, endpoint URL (https, port 443). Default `example.com` if unset; `deploy.sh` writes `stage.monroecountyemcomm.org`. |
| | `PORT` | HTTP listener port (default `4000`; the stage tunnel's ingress is `localhost:4000`). |
| | `PHX_SERVER` | Starts the HTTP server in a release (set by `bin/server`, and in the stage `app.env`). |
| | `GIT_SHA` | Build identity; written into `app.env` by `deploy.sh`, or baked in by the Dockerfile; default `unknown`. |
| Database | `DATABASE_URL` (required, secret) | Ecto URL for Postgres with PostGIS; sets `McEmcomm.Repo`. On stage, `ecto://postgres:<pw>@localhost/mc_emcomm_prod`. |
| | `POOL_SIZE` | Connection pool size, default `10`. |
| | `ECTO_IPV6` | `true`/`1` adds `:inet6` socket options. Unset on stage. |
| Clustering | `DNS_CLUSTER_QUERY` | DNS query for node discovery; unset on the single-node stage, so `DNSCluster` is ignored. |
| Email (Resend) | `RESEND_API_KEY` (required, secret) | Swoosh adapter for outbound mail. |
| | `MAIL_FROM` (required) | Sender address; must be on a domain verified in Resend. |
| | `RESEND_WEBHOOK_SECRET` (required, secret) | Verifies inbound `email.received` webhook signatures (endpoint `/webhooks/resend`). In dev it defaults to a fixed fake secret. |
| Object storage (S3-compatible) | `BUCKET_NAME` (required) | Private upload bucket (`s3_bucket`). |
| | `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_REGION`, `AWS_ENDPOINT_URL_S3` | Read directly by `req_s3`. `AWS_ENDPOINT_URL_S3` is also mirrored to `storage_url` so the Content-Security-Policy can name the bucket origin. |
| Sightings / maps | `MC_EMCOMM_QR_BASE_URL` | Origin encoded into sighting QR codes (default `http://localhost:4000`). |
| | `MC_EMCOMM_SIGHTING_RAW_RETENTION_DAYS` | Retention window for raw sighting data, default `90`. |
| | `MC_EMCOMM_MAP_TILE_URL` | Leaflet tile template, default OSM. |
| | `MC_EMCOMM_NOMINATIM_USER_AGENT` | Identifying UA if geocoding is enabled (placeholder default). |
| APRS-IS | `MC_EMCOMM_APRS_SERVER` / `_PORT` / `_CALLSIGN` / `_PASSCODE` / `_RADIUS_KM` | Defaults `rotate.aprs2.net`, `14580`, `WB2EOC`, `-1` (receive-only, never transmits), `25` km. See [APRS-IS](../integrations/aprs-is.md). |
| MCP / OAuth | `MC_EMCOMM_MCP_ENABLED` | `true` or `1` enables. **Defaults to off in prod** (on in dev). Not consulted in test, where `config/test.exs` is authoritative. |
| | `MC_EMCOMM_MCP_RESOURCE_URL` | Token audience and the `/mcp` URL users enter in Claude; default `https://<PHX_HOST>/mcp` in prod. |
| | `MC_EMCOMM_OAUTH_ISSUER` | Authorization server issuer; default `https://<PHX_HOST>` in prod. |
| | `MC_EMCOMM_MCP_ACCESS_TOKEN_TTL` / `_REFRESH_TOKEN_TTL` / `_AUTH_CODE_TTL` | Seconds: `900`, `2592000` (30 days), `60`. |
| | `MC_EMCOMM_MCP_RATE_LIMIT` | Requests per minute, default `120`. |
| | `MC_EMCOMM_MCP_STATIC_CLIENT_ID` / `_SECRET` | Optional pre-registered client; only applied when the ID is present. |
| Observability | `METRICS_PORT` | Private Prometheus listener, default `9091`; not routed by the tunnel. |
| | `OTEL_EXPORTER_OTLP_ENDPOINT` / `_HEADERS` / `_PROTOCOL` | Tracing is switched to the OTLP exporter only when an endpoint is set; otherwise stays quiet. |

### Storage client configuration

File access goes through `McEmcomm.Storage`, which looks up `:storage_client` with `Application.get_env/3`. The default, and what dev and prod use, is `McEmcomm.Storage.S3` (a `McEmcomm.Storage.Client` behaviour implementation over `ReqS3`); `config/test.exs` sets `McEmcomm.StorageMock` instead, so tests never touch the network. `McEmcomm.Storage.S3` reads the bucket with `Application.fetch_env!(:mc_emcomm, :s3_bucket)`, which `runtime.exs` populates from `BUCKET_NAME` only in prod, so the bucket variable is the one setting an operator must provide. Behaviour relevant to operations:

- Upload form presigns (`presign_upload/2`) are valid for one hour and carry a POST-policy size cap of 8,000,000 bytes, so the limit is enforced by the bucket and not only by the browser.
- Download URLs are presigned for 300 seconds (`download_url_ttl_seconds/0`); `get_object/1` and `delete_object/1` use 60-second presigned URLs, and `get_object/1` returns raw bytes (`decode_body: false`) or `{:error, {:http_status, status}}`.
- `copy_object/2` is a server-side S3 CopyObject signed through `ReqS3.attach/1`, so the bucket credentials must permit it.
- Because the browser posts and fetches directly against the bucket, the Content-Security-Policy needs the bucket origin: that is why `AWS_ENDPOINT_URL_S3` is mirrored into `storage_url`. See [Storage and Uploads](../architecture/storage-and-uploads.md).

Prod also switches the logger to JSON (`LoggerJSON`) with `request_id`, `trace_id`, and `span_id` metadata, and binds the endpoint on all IPv6/IPv4 interfaces.

### Constraints to remember

- **QR base URL must match `PHX_HOST`.** `MC_EMCOMM_QR_BASE_URL` is read separately from `PHX_HOST`, so changing the public origin means setting both to the same origin; QR codes already printed keep working only while the old host still resolves. `deploy.sh` writes both for the stage host on first run.
- **MCP stays disabled in prod** until an operator sets `MC_EMCOMM_MCP_ENABLED=true` in `app.env` (with `MC_EMCOMM_MCP_RESOURCE_URL` and `MC_EMCOMM_OAUTH_ISSUER` for the stage host) and restarts `app`. When disabled every MCP/OAuth route 404s (stored tokens are untouched). When enabled it adds public endpoints on the main listener, not the metrics port. The resource URL must exactly equal the URL users paste into Claude. See [MCP Connector](../integrations/mcp-connector.md) and [OAuth Authorization Server](../integrations/oauth-authorization-server.md).
- `runtime.exs` must not hold compile-time config; it is applied after compilation.
- The MCP feature is stateless (tokens, codes, clients are hashed in Postgres), so overlapping instances or extra nodes need no coordination; only the per-minute rate limiter counts in local memory per node.

## Runbook

Operator commands run on the Sprite as root against the built release, after loading the app's environment. `DEPLOY.md` § Runbook gives the exact `sprite exec -s mc-emcomm-stage -- sudo sh -c "set -a; . /etc/mc-emcomm/app.env; set +a; /opt/mc-emcomm/_build/prod/rel/mc_emcomm/bin/mc_emcomm eval <EXPR>"` prefix (with shell quoting for the expression).

Confirm a deploy with `curl -s https://stage.monroecountyemcomm.org/healthz/version` (the pushed SHA) and `/healthz/ready` (`ready`); inspect with `systemctl status app cloudflared-stage postgresql` and `journalctl -u app`.

### First administrator

Nothing in the deploy path seeds an admin (migrations create schema only; `priv/repo/seeds.exs` is dev-only). Register through the site, then evaluate `McEmcomm.Release.promote_admin("you@example.org")` with the prefix above.

`promote_admin/1` looks the user up by email, approves the account's member profile through `Members.ensure_approved/2` (an audit row, no email), and then calls `Accounts.promote_to_admin/1`. It returns `{:ok, user}`, `{:error, :not_found}` for an unknown email, or `{:error, :no_profile}` when the account has no member profile, and prints a message in each case. It is idempotent. Deactivating or rejecting a member clears the admin flag again. See [Membership and Accounts](../concepts/membership-and-accounts.md).

### Resetting two-factor authentication

For a member who lost both their authenticator and all eight recovery codes, verify identity out of band, then evaluate `McEmcomm.Release.disable_totp("you@example.org")`.

`disable_totp/1` is idempotent: it forgets the TOTP secret and deletes the recovery codes, but leaves existing sessions alone. The member logs in with a password or magic link and can re-enroll.

### Rotating the database password

The app connects as the `postgres` role over TCP to `localhost`. Its password lives in two places: `/etc/mc-emcomm/postgres-password` and the `DATABASE_URL` line of `app.env`. Rotation (`DEPLOY.md` § Runbook) writes a new random password to the first, runs `ALTER USER postgres PASSWORD ...`, rewrites `DATABASE_URL` with `sed`, and restarts `app`, all in one command; then confirm `/healthz/ready`. Never print the password to a shared log or transcript. (`SPEC.md` §16 still says rotation must use a `schema_admin` role; that wording comes from the removed managed-Postgres setup, and `DEPLOY.md` describes the current procedure.)

### Other operator actions

- Rotating the MCP static client secret means editing `app.env` and restarting `app`; existing Claude connections must reconnect.
- Revoking every MCP token immediately: `McEmcomm.Repo.update_all(McEmcomm.OAuth.Token, set: [revoked_at: DateTime.utc_now(:second)])` via `eval`; each member then reconnects through consent. Per-member revocation is done by deactivating the membership.
- Rolling back a migration uses `McEmcomm.Release.rollback/2` (repo, version) from `eval`. Rolling back code is a push of an earlier commit to the deploy branch.
