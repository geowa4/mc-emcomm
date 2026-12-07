---
type: operations guide
title: Deployment and Configuration
description: How the app is built into a release image, deployed blue-green on Fly.io, configured through env vars in config/runtime.exs, and operated (first deploy, custom domain, first admin, 2FA reset, DB credential rotation).
tags: [deployment, fly-io, docker, release, runtime-config, runbook, operations]
verified:
  - by: openwiki/0.9.0
    at: 2026-12-07T22:04:48.804Z
sources:
  - id: openwiki-source-715dace563ef484b6e8bd1e2
    resource: repo://.dockerignore
  - id: openwiki-source-623d21656e31ebf3d3869697
    resource: repo://config/runtime.exs
  - id: openwiki-source-fa15ffc6f9454a0d3c49d23a
    resource: repo://config/test.exs
  - id: openwiki-source-1a6effb048d19cdd34576d31
    resource: repo://DEPLOY.md
  - id: openwiki-source-bb1ebe868e35e9e500714501
    resource: repo://Dockerfile
  - id: openwiki-source-50b78d4ee333d20a569d0118
    resource: repo://fly.toml
  - id: openwiki-source-a21487de0348af808875a97c
    resource: repo://lib/mc_emcomm/release.ex
  - id: openwiki-source-33d5629953d63ec6ef5e131d
    resource: repo://lib/mc_emcomm/storage.ex
  - id: openwiki-source-da3b2fb04bbdf24e7254f5e9
    resource: repo://lib/mc_emcomm/storage/s3.ex
  - id: openwiki-source-19fbc20699a8fb92055ed928
    resource: repo://mix.exs
  - id: openwiki-source-2949338bbb27e5d4a8437877
    resource: repo://rel/env.sh.eex
  - id: openwiki-source-357f2e9c83f416a33a7423bb
    resource: repo://rel/overlays/bin/migrate
  - id: openwiki-source-ea66ac51c429646e988e0451
    resource: repo://rel/overlays/bin/server
generated: { by: "claude-code", at: "2026-12-07T22:04:48.804Z" }
---

# Deployment and Configuration

Production runs as an Elixir release in a Docker image on Fly.io, deployed **blue-green**, with Postgres (PostGIS) and a Tigris bucket as backing services. Everything environment-specific is read at boot from environment variables in `config/runtime.exs`; secrets are Fly secrets and are never committed. The operator reference is `DEPLOY.md`; this page explains the moving parts. For the automation that triggers deploys see [CI and Deploy Pipeline](ci-and-deploy-pipeline.md); for probes and metrics see [Observability and Health](observability-and-health.md); for migration authoring see [Database Migrations](../workflows/database-migrations.md); for local setup see [Dev Environment](dev-environment.md).

## Build: Dockerfile and release

The `Dockerfile` is a two-stage build.

- **Builder** (`hexpm/elixir` image, pinned via `ELIXIR_VERSION` / `OTP_VERSION` / `DEBIAN_VERSION` args, `MIX_ENV=prod`): fetches deps, compiles them against `config/config.exs` and `config/prod.exs` only (so config changes recompile deps), then runs `mix assets.setup`, `mix compile`, `mix assets.deploy`, and finally `mix release`. `config/runtime.exs` is copied late, because changing it needs no recompilation.
- **Final** (plain Debian slim, same Debian version as the builder; Debian rather than Alpine to avoid DNS and NIF problems): installs only runtime libs and sets a UTF-8 locale, copies the release, runs as `nobody`, and starts with `CMD ["/app/bin/server"]`.
- `GIT_SHA` is a build arg baked into the image as an env var. The remote Fly builder never sees `.git`, so it must be passed explicitly: `fly deploy --remote-only --build-arg GIT_SHA="$(git rev-parse HEAD)"` (the deploy workflow does this). `runtime.exs` exposes it as `:git_sha` (served at `/healthz/version`) and as the OpenTelemetry `service.version`. Baking it into the image keeps it correct across rollbacks.

The build context is trimmed by `.dockerignore`: it drops `.git` (except `.git/HEAD` and `.git/refs`), `_build/`, `deps/`, `test/`, `cover/`, `doc/`, `tmp/`, crash dumps, `/assets/node_modules/`, the generated `priv/static/assets/` and `cache_manifest.json` (all fetched and built inside the image instead), and the `/docs/` static wiki export that GitHub Pages serves. Nothing in the image build therefore depends on locally built artifacts.

### Dependencies and release composition (`mix.exs`, `mix.lock`)

- The Dockerfile copies `mix.exs` and `mix.lock` first and runs `mix deps.get --only prod`, so the lockfile pins exactly what ships and dev/test-only tooling (credo, dialyxir, mix_audit, sobelow, igniter, usage_rules, tidewave, sprites, mox, phoenix_test and so on) is not fetched into the image. The `dev/` directory (`mix sprite.*`, podman, `dev.server` tasks) is compiled only in `:dev` and `:test` via `elixirc_paths/1`, never into a release.
- Pinned toolchain: Elixir `~> 1.20` in `mix.exs`, with the Dockerfile defaults `ELIXIR_VERSION=1.20.3`, `OTP_VERSION=28.3.3`, `DEBIAN_VERSION=trixie-20260824-slim`.
- Runtime stack: Phoenix 1.8 / LiveView 1.2 on Bandit, Ecto with Postgrex and `geo`/`geo_postgis`, `req_s3` for Tigris, Swoosh with `req` for Resend, Argon2 and `nimble_totp` for auth, PromEx plus the OpenTelemetry packages and `logger_json` for observability. Assets use the standalone `tailwind` and `esbuild` packages (no Node), with `heroicons` and `daisyui` fetched from GitHub tags as non-compiled sources; `mix assets.deploy` minifies and digests them.
- `releases/0` lists `opentelemetry_exporter: :permanent` and `opentelemetry: :temporary`, so the exporter starts first and outlives the SDK on shutdown. Keep this ordering if the OpenTelemetry deps change.
- After any dependency change run `mix usage_rules.sync` and commit the result; CI fails on drift. `mix audit` (`hex.audit` plus `deps.audit`) checks the lock against advisories; the single acknowledged id in `acknowledged_advisory_ids/0` concerns `gun`, which is reachable only through the dev-only Sprites SDK. See [CI and Deploy Pipeline](ci-and-deploy-pipeline.md).

Release entrypoints (`rel/overlays/bin`):

| Script | Behaviour |
| --- | --- |
| `bin/server` | `PHX_SERVER=true exec ./mc_emcomm start`; `runtime.exs` only sets `server: true` on the endpoint when `PHX_SERVER` is set. |
| `bin/migrate` | `eval McEmcomm.Release.migrate`, which runs every repo's migrations `:up`. Used as Fly's `release_command`. |

`rel/env.sh.eex` is guarded by `FLY_APP_NAME`, so it only takes effect on Fly. There it enables IPv6 Erlang distribution (`-proto_dist inet6_tcp`), names the node `<app>-<image ref suffix>@<FLY_PRIVATE_IP>`, sets `ECTO_IPV6=true` (which adds `:inet6` socket options to the Repo) and `DNS_CLUSTER_QUERY=<app>.internal` for DNS-based clustering. Outside Fly (local containers, other hosts) none of this applies and the release boots normally.

`McEmcomm.Release` (`lib/mc_emcomm/release.ex`) is the Mix-free toolbox inside the release: `migrate/0`, `rollback/2`, and the operator functions `promote_admin/1` and `disable_totp/1` (see [Runbook](#runbook)). It starts `:ssl` and loads the app but does not start the full supervision tree; the operator functions use `Ecto.Migrator.with_repo/2` to start only the Repo.

## Fly.io deploy flow

```mermaid
flowchart TD
    A["fly deploy --remote-only with GIT_SHA"] --> B["Build image from Dockerfile"]
    B --> C["release_command: /app/bin/migrate"]
    C -->|fails| X["Deploy aborted, old machines keep serving"]
    C -->|succeeds| D["Start new machines (green)"]
    D --> E["Wait for /healthz/ready to pass"]
    E --> F["Route traffic to new machines"]
    F --> G["Stop old machines (blue)"]
```

Caption: blue-green rollout as configured in `fly.toml`; migrations run before any new machine starts.

Key `fly.toml` settings and why they matter:

- `[deploy] strategy = "bluegreen"` and `release_command = "/app/bin/migrate"`: migrations run once per deploy, against the database that the still-running old version is using. Because old and new code overlap, migrations and code must stay compatible across one version (see [Database Migrations](../workflows/database-migrations.md)).
- `[http_service] min_machines_running = 1` is **mandatory**. With `auto_stop_machines = "stop"` Fly would otherwise stop the machine and with it the background GenServers: the health probe, PromEx, and schedulers.
- `force_https = true`, `internal_port = 8080`; `[env]` sets `PORT=8080`, `METRICS_PORT=9091`, and `PHX_HOST` to the Fly subdomain.
- Health: the service check `GET /healthz/ready` (10 s grace/interval, 2 s timeout) **gates routing**, and blue-green waits for it. A separate `[checks.live]` hits `/healthz/live` every 15 s independently of routing.
- `[metrics]` exposes port 9091 `/metrics` to Fly's scraper over the private network only; it is never a public service.
- VM: `shared` CPU, 1 CPU, 1 GB. `kill_signal = "SIGTERM"`. Primary region `iad`.
- Fly app names cannot contain underscores, so `app` and `PHX_HOST` use the kebab-case name (`mc-emcomm`); `mix mc_emcomm.rename` rewrites both.

Continuous deployment (`.github/workflows/deploy.yml`, driven by the `FLY_APP` repo variable, a one-app `FLY_API_TOKEN` secret, and a `production` environment limited to the default branch) is covered in [CI and Deploy Pipeline](ci-and-deploy-pipeline.md).

## Runtime configuration (`config/runtime.exs`)

`runtime.exs` runs for every environment at boot, after compilation, so it is the only place for values that differ per deployment. Prod-only blocks use `System.fetch_env!`/explicit `raise`, so **the release refuses to boot if a required variable is missing**: `DATABASE_URL`, `SECRET_KEY_BASE`, `RESEND_API_KEY`, `MAIL_FROM`, `RESEND_WEBHOOK_SECRET`, `BUCKET_NAME`. Never commit secrets; set them with `fly secrets set` (use `--stage` on first deploy so they ship with the deploy instead of triggering a release each). Secrets take precedence over `[env]` in `fly.toml`.

### Environment variables by integration

| Integration | Variable | Purpose / default |
| --- | --- | --- |
| Core / endpoint | `SECRET_KEY_BASE` (required, secret) | Signs and encrypts cookies; generate with `mix phx.gen.secret`. |
| | `PHX_HOST` | Public host: account email links, canonical/Open Graph URLs, `sitemap.xml`, endpoint URL (https, port 443). Default `example.com` if unset; set to the Fly subdomain in `fly.toml`. |
| | `PORT` | HTTP listener port (default `4000`; `8080` on Fly). |
| | `PHX_SERVER` | Starts the HTTP server in a release (set by `bin/server`). |
| | `GIT_SHA` | Build identity, baked in by the Dockerfile; default `unknown`. |
| Database | `DATABASE_URL` (required, secret) | Ecto URL for Postgres with PostGIS; sets `McEmcomm.Repo`. |
| | `POOL_SIZE` | Connection pool size, default `10`. |
| | `ECTO_IPV6` | `true`/`1` adds `:inet6` socket options (set automatically on Fly by `env.sh.eex`). |
| Clustering | `DNS_CLUSTER_QUERY` | DNS query for node discovery (set on Fly to `<app>.internal`). |
| Email (Resend) | `RESEND_API_KEY` (required, secret) | Swoosh adapter for outbound mail. |
| | `MAIL_FROM` (required) | Sender address; must be on a domain verified in Resend. |
| | `RESEND_WEBHOOK_SECRET` (required, secret) | Verifies inbound `email.received` webhook signatures (endpoint `/webhooks/resend`). In dev it defaults to a fixed fake secret. |
| Object storage (Tigris) | `BUCKET_NAME` (required) | Private upload bucket (`s3_bucket`). |
| | `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_REGION`, `AWS_ENDPOINT_URL_S3` | Read directly by `req_s3`; all set by `fly storage create`. `AWS_ENDPOINT_URL_S3` is also mirrored to `storage_url` so the Content-Security-Policy can name the bucket origin. |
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
| Observability | `METRICS_PORT` | Private Prometheus listener, default `9091`. |
| | `OTEL_EXPORTER_OTLP_ENDPOINT` / `_HEADERS` / `_PROTOCOL` | Tracing is switched to the OTLP exporter only when an endpoint is set; otherwise stays quiet. |

### Storage client configuration

File access goes through `McEmcomm.Storage`, which looks up `:storage_client` with `Application.get_env/3`. The default, and what dev and prod use, is `McEmcomm.Storage.S3` (a `McEmcomm.Storage.Client` behaviour implementation over `ReqS3`); `config/test.exs` sets `McEmcomm.StorageMock` instead, so tests never touch the network. `McEmcomm.Storage.S3` reads the bucket with `Application.fetch_env!(:mc_emcomm, :s3_bucket)`, which `runtime.exs` populates from `BUCKET_NAME` only in prod, so the bucket variable is the one setting an operator must provide. Behaviour relevant to operations:

- Upload form presigns (`presign_upload/2`) are valid for one hour and carry a POST-policy size cap of 8,000,000 bytes, so the limit is enforced by the bucket and not only by the browser.
- Download URLs are presigned for 300 seconds (`download_url_ttl_seconds/0`); `get_object/1` and `delete_object/1` use 60-second presigned URLs, and `get_object/1` returns raw bytes (`decode_body: false`) or `{:error, {:http_status, status}}`.
- `copy_object/2` is a server-side S3 CopyObject signed through `ReqS3.attach/1`, so the bucket credentials must permit it.
- Because the browser posts and fetches directly against the bucket, the Content-Security-Policy needs the bucket origin: that is why `AWS_ENDPOINT_URL_S3` is mirrored into `storage_url`. See [Storage and Uploads](../architecture/storage-and-uploads.md).

Prod also switches the logger to JSON (`LoggerJSON`) with `request_id`, `trace_id`, and `span_id` metadata, and binds the endpoint on all IPv6/IPv4 interfaces.

### Constraints to remember

- **QR base URL must match `PHX_HOST`.** `MC_EMCOMM_QR_BASE_URL` is read separately from `PHX_HOST`, so changing the public origin means setting both to the same origin; QR codes already printed keep working only while the old host still resolves.
- **MCP stays disabled in prod** until an operator sets `MC_EMCOMM_MCP_ENABLED=true`. When disabled every MCP/OAuth route 404s (stored tokens are untouched). When enabled it adds public endpoints on the main listener, not the metrics port. The resource URL must exactly equal the URL users paste into Claude. See [MCP Connector](../integrations/mcp-connector.md) and [OAuth Authorization Server](../integrations/oauth-authorization-server.md).
- `runtime.exs` must not hold compile-time config; it is applied after compilation.
- The MCP feature is stateless (tokens, codes, clients are hashed in Postgres), so blue-green overlap and multiple machines need no coordination; only the per-minute rate limiter counts in local memory per machine.

## First deploy

1. `fly apps create <app> --org <org>`.
2. Create a database. Use Managed Postgres (`fly mpg create ... --pg-major-version 17 --enable-postgis-support`) for anything real (backups, PITR, HA). Postgres 17 with PostGIS is what CI and local dev use; fall back to 16 if unavailable in the region. Then `fly mpg attach <cluster-id> --app <app>` sets `DATABASE_URL`. Unmanaged `fly postgres` is for throwaway testing only (and needs at least 512 MB).
3. **Manually enable PostGIS.** The app connects as the non-superuser `schema_admin` role and PostGIS is not a trusted extension, so the first migration's `CREATE EXTENSION postgis` fails with "permission denied" until it is toggled on in the cluster dashboard (Extensions, select the `fly-db` database). `citext` is trusted and needs nothing. `flyctl` has no command for this.
4. `fly storage create --name <app>-uploads --org <org> --app <app>` sets `BUCKET_NAME` and the `AWS_*` secrets.
5. `fly secrets set --stage SECRET_KEY_BASE=... RESEND_API_KEY=... RESEND_WEBHOOK_SECRET=... MAIL_FROM=...`.
6. `fly deploy --remote-only --build-arg GIT_SHA="$(git rev-parse HEAD)"`, then verify `curl https://<app>.fly.dev/healthz/ready` returns `ready`, `/healthz/version` returns the SHA, and `fly checks list` shows live and readiness passing.
7. Point the Resend `email.received` webhook at `https://<app>.fly.dev/webhooks/resend` and set `RESEND_WEBHOOK_SECRET` to the signing secret Resend shows.

Both `fly mpg` commands print the connection string including the password; treat scrollback, CI logs, and agent transcripts as tainted and see credential rotation below.

## Custom domain

`PHX_HOST` drives account email links, canonical and Open Graph URLs, and `sitemap.xml`, so serving on your own domain without updating it points search engines and previews at the Fly subdomain.

```sh
fly certs add --app <app> example.org
fly certs add --app <app> www.example.org
fly certs show --app <app> example.org   # DNS records to create
fly secrets set --app <app> PHX_HOST=example.org MC_EMCOMM_QR_BASE_URL=https://example.org
```

Create the A/AAAA (or CNAME) and `_acme-challenge` records, wait for `fly certs check` to report issuance, then verify after the machines roll that `<link rel="canonical">` and `robots.txt`'s `Sitemap:` line name the new host. If MCP is enabled and should live elsewhere than the site, also set `MC_EMCOMM_MCP_RESOURCE_URL` and `MC_EMCOMM_OAUTH_ISSUER`; both default from `PHX_HOST`.

## Runbook

All commands run against the release on a machine via `fly ssh console --app <app> -C "/app/bin/mc_emcomm eval '...'"`.

### First administrator

Nothing in the deploy path seeds an admin (migrations create schema only; `priv/repo/seeds.exs` is dev-only). Register through the site, then run:

```sh
fly ssh console --app <app> -C "/app/bin/mc_emcomm eval 'McEmcomm.Release.promote_admin(\"you@example.org\")'"
```

`promote_admin/1` looks the user up by email, approves the account's member profile through `Members.ensure_approved/2` (an audit row, no email), and then calls `Accounts.promote_to_admin/1`. It returns `{:ok, user}`, `{:error, :not_found}` for an unknown email, or `{:error, :no_profile}` when the account has no member profile, and prints a message in each case. It is idempotent. Deactivating or rejecting a member clears the admin flag again. See [Membership and Accounts](../concepts/membership-and-accounts.md).

### Resetting two-factor authentication

For a member who lost both their authenticator and all eight recovery codes, verify identity out of band, then:

```sh
fly ssh console --app <app> -C "/app/bin/mc_emcomm eval 'McEmcomm.Release.disable_totp(\"you@example.org\")'"
```

`disable_totp/1` is idempotent: it forgets the TOTP secret and deletes the recovery codes, but leaves existing sessions alone. The member logs in with a password or magic link and can re-enroll.

### Rotating the database credential

Order matters for zero downtime:

```sh
fly mpg users create <cluster-id> --username <new-user> --role schema_admin
fly mpg attach <cluster-id> --app <app> --username <new-user>   # rewrites DATABASE_URL
fly status --app <app>        # wait until only the new machine version remains
fly mpg users delete <cluster-id> --username <old-user>
```

- The role **must** be `schema_admin`: MPG tables are owned by that shared role, so a new `schema_admin` user inherits ownership and migrations keep working. A `writer` user can read and write but fails every `ALTER TABLE` and the migrator's lock on `schema_migrations`.
- `attach` sets an unstaged secret, so machines roll and new ones pass the readiness gate on the new credential before the old ones stop.
- Deleting a user kills its live connections immediately. Delete the old user only after the old machines are gone; otherwise the pool cannot reconnect, `/healthz/ready` fails, and Fly stops routing until a new secret is deployed.

### Other operator actions

- Rotating the MCP static client secret is another `fly secrets set`; existing Claude connections must reconnect.
- Revoking every MCP token immediately: `McEmcomm.Repo.update_all(McEmcomm.OAuth.Token, set: [revoked_at: DateTime.utc_now(:second)])` via `eval`; each member then reconnects through consent. Per-member revocation is done by deactivating the membership.
- Rolling back a migration uses `McEmcomm.Release.rollback/2` (repo, version) from `eval`.
