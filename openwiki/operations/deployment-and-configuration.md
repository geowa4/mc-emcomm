---
type: operations guide
title: Deployment and Configuration
description: How the stage instance is provisioned on a DigitalOcean droplet with managed PostgreSQL and a Spaces bucket, delivered by a manual git push to a bare repo whose post-receive hook runs deploy/do/deploy.sh (build release, migrate, restart app.service), served through a Cloudflare Tunnel, configured through env vars in config/runtime.exs and /etc/mc-emcomm/app.env, and operated (first admin, 2FA reset, DB password rotation, MCP token revocation).
tags: [deployment, digitalocean, managed-postgres, spaces, systemd, cloudflare-tunnel, release, runtime-config, runbook, operations]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-24T17:20:22.910Z
sources:
  - id: openwiki-source-623d21656e31ebf3d3869697
    resource: repo://config/runtime.exs
  - id: openwiki-source-fa15ffc6f9454a0d3c49d23a
    resource: repo://config/test.exs
  - id: openwiki-source-1a6effb048d19cdd34576d31
    resource: repo://DEPLOY.md
  - id: openwiki-source-9a6c9172ffd422ba23b4cb0b
    resource: repo://deploy/do/app.service
  - id: openwiki-source-c3724d9f0b166a3da716cd2e
    resource: repo://deploy/do/bootstrap.sh
  - id: openwiki-source-74e54e16f46a5f530a8882b1
    resource: repo://deploy/do/cloudflared-stage.service
  - id: openwiki-source-2a2101abb0d68047b8e73cb5
    resource: repo://deploy/do/deploy.sh
  - id: openwiki-source-fec038be5687f8d413b3fa2f
    resource: repo://deploy/do/git-push.sh
  - id: openwiki-source-c1cbef47a80b279642e4308b
    resource: repo://deploy/do/provision.sh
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
  - id: openwiki-source-c193d40a6466211099cf8338
    resource: repo://SPEC.md
generated: { by: "claude-code", at: "2026-12-24T17:20:22.910Z" }
---

# Deployment and Configuration

The stage instance runs at `https://stage.monroecountyemcomm.org` on a DigitalOcean droplet (`mc-emcomm-stage`, `s-1vcpu-1gb`, Ubuntu 24.04, region `nyc3`). The Elixir release is built **on the droplet itself** from a Git checkout, runs as the systemd unit `app.service`, and is reached only through a Cloudflare Tunnel. The droplet's cloud firewall admits inbound SSH only. The database is a DigitalOcean **managed PostgreSQL 18** cluster (`mc-emcomm-stage-db`) in the same region and VPC, and uploads go to a private DigitalOcean **Space** (S3-compatible bucket). Deploys are **manual only**: nothing deploys on push, on CI success, or on a schedule. The earlier Fly.io deployment (`fly.toml`, `.github/workflows/deploy.yml`, `rel/env.sh.eex`) and the later Sprite stage (`deploy/sprite/`) have both been removed. A repository lint keeps any deploy workflow manual (see [CI and Deployment Guards](ci-and-deploy-pipeline.md)).

Everything environment-specific is read at boot from environment variables in `config/runtime.exs`. On the droplet they live in `/etc/mc-emcomm/app.env` (root, `0600`) and are never committed. The operator reference is `DEPLOY.md`; this page explains the moving parts. For probes and metrics see [Observability and Health](observability-and-health.md). For migration authoring see [Database Migrations](../workflows/database-migrations.md). For local setup see [Dev Environment](dev-environment.md).

| Piece | Where it lives |
| --- | --- |
| Provisioning (operator machine, `doctl`) | `deploy/do/provision.sh` |
| Droplet bootstrap (runs on the droplet over SSH) | `deploy/do/bootstrap.sh`, called by `provision.sh` |
| Git delivery | `deploy/do/git-push.sh HOST [REF]` (creates the bare repo, installs the post-receive hook) |
| Deploy | `deploy/do/deploy.sh`, run as root by the hook |
| App unit | `deploy/do/app.service` |
| Tunnel unit | `deploy/do/cloudflared-stage.service` |
| Database | DigitalOcean managed PostgreSQL 18 (no local `postgresql.service`) |
| Files | DigitalOcean Space `mc-emcomm-stage` |

On the droplet: app environment `/etc/mc-emcomm/app.env`, database CA certificate `/etc/mc-emcomm/ca-certificate.crt`, tunnel token `/etc/cloudflared/stage.env` (root, `0600`), code in `/opt/mc-emcomm`, bare repository `/root/mc-emcomm.git`.

## Stage deploy flow

```mermaid
flowchart TD
    A["Operator: deploy/do/git-push.sh HOST REF"] --> B["git push to root@HOST:/root/mc-emcomm.git, branch DEPLOY_BRANCH (default trunk)"]
    B --> C["post-receive hook: checkout -f into /opt/mc-emcomm"]
    C --> D["env -u GIT_DIR GIT_SHA=new deploy.sh"]
    D --> E["fill missing app.env defaults, check required vars"]
    E --> F["mix deps.get, compile, assets.deploy, release --overwrite"]
    F --> G["bin/migrate (Release.migrate/0)"]
    G -->|fails| X["exit non-zero, app.service not restarted"]
    G -->|succeeds| H["install units, daemon-reload, enable, restart app (and cloudflared-stage if token present)"]
```

Caption: a push to the deploy branch builds, migrates, and restarts in place. A failure before the restart leaves the running service alone.

### Provisioning (`provision.sh` and `bootstrap.sh`)

`SSH_KEY=<fingerprint|id> deploy/do/provision.sh [NAME]` runs from the operator machine and needs `doctl` (authenticated), `jq`, `ssh`, and the `aws` CLI (only to create the Space, since `doctl` cannot create buckets). It is idempotent: resources are found by name and reused, and an existing `/etc/mc-emcomm/app.env` is never overwritten. In order it:

1. Creates the droplet (`s-1vcpu-1gb`, `ubuntu-24-04-x64`, tags `mc-emcomm,stage`, monitoring on) and a cloud firewall `NAME-fw` with inbound TCP 22 only and all outbound. The tunnel is outbound, so no web port is opened.
2. Creates the managed cluster `NAME-db` (`--engine pg --version 18`, `db-s-1vcpu-1gb`, one node, 10240 MiB).
3. Replaces the cluster's **trusted sources** with the droplet alone (`doctl databases firewalls replace ... --rule droplet:<id>`). Nothing else, including the operator's workstation, can connect.
4. Creates the database `mc_emcomm_stage` and the user `mc_emcomm`.
5. Pipes `bootstrap.sh` to the droplet over SSH. Bootstrap adds 2 GB of swap (1 GB of RAM is not enough to compile), build tools, the PostgreSQL **client** (`psql`), the pinned Erlang (prebuilt `builds.hex.pm` OTP tarball under `/usr/local/erlang/<version>`) and Elixir (under `/usr/local/elixir/<version>`), and `cloudflared` from Cloudflare's apt repository.
6. On a first run only (no `app.env` yet), uses a short-lived full-access Spaces key to create the private bucket and set its **CORS rule** (`POST`, `GET`, `HEAD` from `https://APP_HOST`), deletes that key, and creates a separate key scoped read/write to the one bucket for the app.
7. Still on a first run, installs the cluster CA certificate on the droplet and, from the droplet (the only trusted source), runs as `doadmin`: `CREATE EXTENSION IF NOT EXISTS citext`, `CREATE EXTENSION IF NOT EXISTS postgis`, `GRANT mc_emcomm TO doadmin`, and `ALTER DATABASE mc_emcomm_stage OWNER TO mc_emcomm`. The admin connection string is sent as the first line of SSH stdin, never as a command-line argument.
8. Writes `app.env` with `DATABASE_URL` (the cluster's **private** host, as `mc_emcomm`, password percent-encoded, no `?sslmode=`), `DATABASE_CA_CERT_FILE`, `BUCKET_NAME`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_REGION`, `AWS_ENDPOINT_URL_S3`, plus any of `RESEND_API_KEY`, `RESEND_WEBHOOK_SECRET`, `MAIL_FROM` exported in the operator's shell. Secrets are piped over SSH and never printed or written locally.
9. If `TUNNEL_TOKEN` is set, writes `/etc/cloudflared/stage.env`.

Optional inputs: `DROPLET_NAME` (default `NAME` when no argument is given), `DO_REGION` (default `nyc3`; droplet, database and Space share it), `BUCKET_NAME` (default `NAME`), `DB_CLUSTER` (default `NAME-db`), `APP_HOST` (default the stage host, used for the CORS origin).

**Toolchain pins must agree.** `mise.toml` (Erlang `29.2`, Elixir `1.20.5-otp-29`, for local dev), the `otp-version` / `elixir-version` inputs in `.github/workflows/ci.yml` (CI does not read `mise.toml`), and the `ERLANG_VERSION` / `ELIXIR_VERSION` defaults in both `bootstrap.sh` and `deploy.sh` must name the same versions, which `test/project/pipeline_test.exs` checks. Bootstrap installs exactly those builds, and `deploy.sh` puts their directories first on `PATH`. A version bump changes all three in one commit, followed by re-running `bootstrap.sh` on the droplet (`ssh root@HOST bash -s < deploy/do/bootstrap.sh`).

### Database access and TLS

The managed cluster accepts TLS only, on port 25060. Ecto ignores `?sslmode=` in a URL, so `config/runtime.exs` switches TLS on itself:

- `DATABASE_CA_CERT_FILE` set: `ssl: [verify: :verify_peer, cacertfile: ...]` with SNI and HTTPS-style host-name matching against the `DATABASE_URL` host. This is the stage configuration.
- `DATABASE_SSL=true` without a CA file: the same verification against the OS trust store (`:public_key.cacerts_get/0`). A fallback only.
- Neither: `ssl: false`, plain TCP, for a local PostgreSQL.

`test/config/runtime_config_test.exs` evaluates `runtime.exs` as `:prod` to pin all three branches. Because the trusted sources list only the droplet, a rebuilt droplet must be added (`doctl databases firewalls replace <cluster-id> --rule droplet:<new-id>`) before the app can connect. The application user is not a superuser on a managed cluster, which is why provisioning enables the extensions as `doadmin` and the baseline migration finds them already present.

### Git delivery (`git-push.sh`)

`deploy/do/git-push.sh HOST [REF]` is the only delivery path. `HOST` is the droplet's address, always reached as root (the bare repository lives in `/root` and `deploy.sh` must run as root). Over SSH it creates the bare repository `/root/mc-emcomm.git` and `/opt/mc-emcomm`, (re)writes the `post-receive` hook, re-adds a local remote named `do-stage`, and pushes `REF` (default `HEAD`) to `refs/heads/$DEPLOY_BRANCH` (default `trunk`). The branch name is baked into the hook when it is written, so only a push to that branch deploys; other branches are stored without deploying. The hook checks the pushed commit out with `git checkout -f` (`safe.directory='*'`) and runs `deploy.sh` with `GIT_DIR`/`GIT_WORK_TREE` unset and `GIT_SHA` set to the new commit. A Git hook exports `GIT_DIR`, and `mix deps.get` must not see it; `deploy.sh` unsets both again defensively.

Rollback is the same mechanism: force-push an earlier commit to the deploy branch (`git push do-stage +<sha>:refs/heads/trunk`; the `+` is needed because a rollback is not a fast-forward). Migrations are not reversed.

### Deploy (`deploy.sh`)

`deploy.sh` must run as root and is idempotent. In order it:

1. Ensures `/etc/mc-emcomm` (`0700`) and `app.env` exist, then **appends only missing** defaults, never overwriting an existing value: `MIX_ENV=prod`, `PHX_SERVER=true`, `PHX_HOST=stage.monroecountyemcomm.org`, `PORT=4000`, a freshly generated `SECRET_KEY_BASE`, `MC_EMCOMM_QR_BASE_URL` for the same host, and placeholders for `RESEND_API_KEY`, `RESEND_WEBHOOK_SECRET` and `MAIL_FROM` (replaced by hand, or already written by `provision.sh`).
2. Captures the incoming `GIT_SHA` (passed by the hook) before sourcing `app.env`, which would otherwise replace it with the previously recorded value.
3. Sources `app.env` and refuses to continue if `DATABASE_URL`, `BUCKET_NAME`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` or `AWS_ENDPOINT_URL_S3` is missing, pointing the operator at `provision.sh`. It does not create the database; provisioning does.
4. Builds in `/opt/mc-emcomm`: `mix local.hex`/`local.rebar` if missing, `mix deps.get --only prod`, `mix compile` (which generates the colocated CSS/JS that Tailwind needs, so it must come before assets), `mix assets.deploy`, `mix release --overwrite`.
5. Runs `_build/prod/rel/mc_emcomm/bin/migrate` while the previous release is still serving.
6. Only then records the new `GIT_SHA` in `app.env` for `/healthz/version`. A manual run without `GIT_SHA` keeps the recorded value.
7. Installs `app.service` (and `cloudflared-stage.service` when `/etc/cloudflared/stage.env` exists), reloads systemd, then enables and restarts each installed unit.

Because `set -euo pipefail` is on, a failed build or migration exits before steps 6 and 7: the old process keeps running and `GIT_SHA` is unchanged; the push output shows the error. A failed migration comes after `mix release --overwrite`, though, so the release on disk is already the new code, and a crash restart or reboot before the fix would run it against the unmigrated schema. Old code meets the new schema between steps 5 and 7, which is why migrations must stay expand-contract compatible (see [Database Migrations](../workflows/database-migrations.md)). The restart itself is an in-place stop/start on one node, not a blue-green handover.

### Systemd units and the tunnel

- `app.service` runs `/opt/mc-emcomm/_build/prod/rel/mc_emcomm/bin/server` as root from `/opt/mc-emcomm` with `EnvironmentFile=/etc/mc-emcomm/app.env`, `Type=simple`, `Restart=always` with `RestartSec=2`, ordered after (and wanting) `network-online.target`, and `WantedBy=multi-user.target` so it starts at boot. Running as root is deliberate, per the unit's own comment. There is no local `postgresql.service` dependency, because the database is the managed cluster. The app must stay up continuously: the health probe, PromEx, the retention scrubber and the APRS client are in-process background workers.
- `cloudflared-stage.service` runs `cloudflared tunnel --no-autoupdate run` with `TUNNEL_TOKEN` from `/etc/cloudflared/stage.env` (root, `0600`, never committed), as root, ordered after `network-online.target` and `app.service`, with `Restart=always`, `RestartSec=2` and `WantedBy=multi-user.target`. The binary is `/usr/bin/cloudflared` (installed by `bootstrap.sh`). `deploy.sh` installs, enables and restarts it only once the token file exists; without the file the unit is never installed. After a deploy, confirm the tunnel is healthy in the Cloudflare dashboard and that `curl -sI https://stage.monroecountyemcomm.org/` returns the site.
- The tunnel `mc-emcomm-stage` has the public hostname `stage.monroecountyemcomm.org` (a proxied CNAME to `<tunnel-id>.cfargotunnel.com`; no A record to the droplet) pointing at `http://localhost:4000`. That ingress is configured on the tunnel in the Cloudflare dashboard, not in a local config file, because the unit runs with a token. Because `cloudflared` reaches the app over loopback, `McEmcommWeb.ClientIP` trusts its `CF-Connecting-IP` header for the visitor's address (see [Security Hardening](../concepts/security-hardening.md)). When moving the tunnel to a new host, stop the old connector first.
- TLS terminates at Cloudflare. `force_ssl` in `config/prod.exs` relies on `x-forwarded-proto` and excludes `/healthz/live`, `/healthz/ready` and the hosts `localhost`/`127.0.0.1`, so on-host probes work over plain HTTP.

### Spaces (file storage)

The app's Spaces key is scoped read/write to the one bucket and cannot change bucket settings. Browsers POST uploads straight to the Space with a form the app presigns, which is a cross-site request, so the bucket's CORS rule must allow the app origin. `provision.sh` sets it on a new Space. `DEPLOY.md` § Spaces has the commands to repair it with a temporary full-access key and a preflight check. Rotate the app key by creating a new bucket-scoped key, updating the two `AWS_*` key variables in `app.env`, restarting `app`, and deleting the old key. DigitalOcean does not back up Spaces objects.

## Build: the release

There is no Dockerfile. The only build path is the native one in `deploy.sh` described above: `mix release` on the droplet with the Erlang/Elixir that `bootstrap.sh` installed. `config/runtime.exs` reads `GIT_SHA` from the environment at runtime and exposes it as `:git_sha` (served at `/healthz/version`) and as the OpenTelemetry `service.version`; a release started without it reports `unknown`.

### Dependencies and release composition (`mix.exs`, `mix.lock`)

- The build runs `mix deps.get --only prod`, so the lockfile pins exactly what ships and dev/test-only tooling (credo, dialyxir, mix_audit, sobelow, tidewave, mox, phoenix_test and so on) is not fetched. The `dev/` directory (podman, `dev.server` and `sync` tasks) is compiled only in `:dev` and `:test` via `elixirc_paths/1`, never into a release.
- Pinned toolchain: Elixir `~> 1.20` in `mix.exs`; the exact versions are the three pins above.
- Runtime stack: Phoenix 1.8 / LiveView 1.2 on Bandit, Ecto with Postgrex and `geo`/`geo_postgis`, `req_s3` for the S3-compatible bucket, Swoosh with `req` for Resend, Argon2 and `nimble_totp` for auth, PromEx plus the OpenTelemetry packages and `logger_json` for observability. Assets use the standalone `tailwind` and `esbuild` packages (no Node), with `heroicons` and `daisyui` fetched from GitHub tags as non-compiled sources; `mix assets.deploy` minifies and digests them.
- `releases/0` lists `opentelemetry_exporter: :permanent` and `opentelemetry: :temporary`, so the exporter starts first and outlives the SDK on shutdown. Keep this ordering if the OpenTelemetry deps change.
- A new dependency must pass `test/project/dependencies_test.exs` (allowed licenses, refused packages). `mix audit` (`hex.audit` plus `deps.audit`) checks the lock against advisories with none acknowledged. See [CI and Deployment Guards](ci-and-deploy-pipeline.md).

Release entrypoints (`rel/overlays/bin`):

| Script | Behaviour |
| --- | --- |
| `bin/server` | `PHX_SERVER=true exec ./mc_emcomm start`; `runtime.exs` only sets `server: true` on the endpoint when `PHX_SERVER` is set. `app.service` runs it. |
| `bin/migrate` | `eval McEmcomm.Release.migrate`, which runs every repo's migrations `:up`. Called by `deploy.sh` before the restart. |

There is no `rel/env.sh.eex` any more: the Fly-only hook that configured IPv6 distribution, `ECTO_IPV6` and `DNS_CLUSTER_QUERY` was removed, so the release runs as a single unclustered node unless those variables are set by hand.

`McEmcomm.Release` (`lib/mc_emcomm/release.ex`) is the Mix-free toolbox inside the release: `migrate/0`, `rollback/2`, and the operator functions `promote_admin/1` and `disable_totp/1` (see [Runbook](#runbook)). It starts `:ssl` and loads the app but does not start the full supervision tree; the operator functions use `Ecto.Migrator.with_repo/2` to start only the Repo.

## Runtime configuration (`config/runtime.exs`)

`runtime.exs` runs for every environment at boot, after compilation, so it is the only place for values that differ per deployment. Prod-only blocks use `System.fetch_env!`/explicit `raise`, so **the release refuses to boot if a required variable is missing**: `DATABASE_URL`, `SECRET_KEY_BASE`, `RESEND_API_KEY`, `MAIL_FROM`, `RESEND_WEBHOOK_SECRET`, `BUCKET_NAME`. Never commit secrets. On the droplet, edit `/etc/mc-emcomm/app.env` and run `systemctl restart app` (or `ssh root@HOST systemctl restart app`). The placeholders `deploy.sh` writes for Resend and `MAIL_FROM` satisfy the boot check but must be replaced before mail works. `MAIL_FROM` must be a bare address on the verified domain (`stage@monroecountyemcomm.org`), not `Name <addr>`: the app adds the display name itself and Resend rejects a doubled one with a 422.

### Environment variables by integration

| Integration | Variable | Purpose / default |
| --- | --- | --- |
| Core / endpoint | `SECRET_KEY_BASE` (required, secret) | Signs and encrypts cookies; `deploy.sh` generates one on first run. |
| | `PHX_HOST` | Public host: account email links, canonical/Open Graph URLs, `sitemap.xml`, endpoint URL (https, port 443). Default `example.com` if unset; `deploy.sh` writes `stage.monroecountyemcomm.org`. |
| | `PORT` | HTTP listener port (default `4000`; the stage tunnel's ingress is `localhost:4000`). |
| | `PHX_SERVER` | Starts the HTTP server in a release (set by `bin/server`, and in the stage `app.env`). |
| | `GIT_SHA` | Build identity; written into `app.env` by `deploy.sh` after a successful build and migration; default `unknown`. |
| Database | `DATABASE_URL` (required, secret) | Ecto URL for Postgres with PostGIS; sets `McEmcomm.Repo`. On stage, `ecto://mc_emcomm:<pw>@<private host>:25060/mc_emcomm_stage`, without `?sslmode=`. |
| | `DATABASE_CA_CERT_FILE` | Cluster CA certificate; when set, the Repo uses verified TLS (`verify_peer`, SNI, host-name check). On stage `/etc/mc-emcomm/ca-certificate.crt`. |
| | `DATABASE_SSL` | `true`/`1` enables verified TLS against the OS trust store when no CA file is given. Fallback only. |
| | `POOL_SIZE` | Connection pool size, default `10`. |
| | `ECTO_IPV6` | `true`/`1` adds `:inet6` socket options. Unset on stage. |
| Clustering | `DNS_CLUSTER_QUERY` | DNS query for node discovery; unset on the single-node stage, so `DNSCluster` is ignored. |
| Email (Resend) | `RESEND_API_KEY` (required, secret) | Swoosh adapter for outbound mail. |
| | `MAIL_FROM` (required) | Sender address; must be on a domain verified in Resend. |
| | `RESEND_WEBHOOK_SECRET` (required, secret) | Verifies inbound `email.received` webhook signatures (endpoint `/webhooks/resend`). In dev it defaults to a fixed fake secret. |
| Object storage (S3-compatible) | `BUCKET_NAME` (required) | Private upload bucket (`s3_bucket`); on stage the Space name. |
| | `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_REGION`, `AWS_ENDPOINT_URL_S3` | Read directly by `req_s3`. On stage a bucket-scoped Spaces key, `AWS_REGION=nyc3`, `AWS_ENDPOINT_URL_S3=https://nyc3.digitaloceanspaces.com`. `AWS_ENDPOINT_URL_S3` is also mirrored to `storage_url` so the Content-Security-Policy can name the bucket origin. |
| Sightings / maps | `MC_EMCOMM_QR_BASE_URL` | Origin encoded into asset QR codes and sighting links (default `http://localhost:4000`). Canonical URLs, the sitemap and email links use `PHX_HOST` instead. |
| | `MC_EMCOMM_SIGHTING_RAW_RETENTION_DAYS` | Retention window for raw sighting data, default `90`. |
| | `MC_EMCOMM_MAP_TILE_URL` | Leaflet tile template, default OSM. |
| | `MC_EMCOMM_NOMINATIM_USER_AGENT` | Identifying UA if geocoding is enabled (placeholder default). |
| APRS-IS | `MC_EMCOMM_APRS_SERVER` / `_PORT` / `_CALLSIGN` / `_PASSCODE` / `_RADIUS_KM` | Defaults `rotate.aprs2.net`, `14580`, `WB2EOC`, `-1` (receive-only, never transmits), `25` km. See [APRS-IS](../integrations/aprs-is.md). |
| MCP / OAuth | `MC_EMCOMM_MCP_RESOURCE_URL` | Token audience and the `/mcp` URL users enter in Claude; default `https://<PHX_HOST>/mcp` in prod. |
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

- **QR base URL must match `PHX_HOST`.** `MC_EMCOMM_QR_BASE_URL` (QR codes and sighting links) is read separately from `PHX_HOST` (canonical URLs, sitemap, email links), and the bucket's CORS origin comes from `APP_HOST` in `provision.sh`, so changing the public origin means updating all three; QR codes already printed keep working only while the old host still resolves. `deploy.sh` writes the first two for the stage host on first run.
- **MCP is always on.** There is no enable switch; the connector and its OAuth routes are public endpoints on the main listener (not the metrics port) in every environment. Its resource URL and issuer default to `https://$PHX_HOST/mcp` and `https://$PHX_HOST`, so stage needs no MCP configuration unless the public URL differs from `PHX_HOST`. The resource URL must exactly equal the URL users paste into Claude. See [MCP Connector](../integrations/mcp-connector.md) and [OAuth Authorization Server](../integrations/oauth-authorization-server.md).
- `runtime.exs` must not hold compile-time config; it is applied after compilation.
- The MCP feature is stateless (tokens, codes, clients are hashed in Postgres), so extra nodes would need no coordination; only the per-minute rate limiter counts in local memory per node.

## Runbook

Operator commands run on the droplet as root (`ssh root@HOST`, or `doctl compute ssh mc-emcomm-stage`) against the built release, after loading the app's environment: `set -a; . /etc/mc-emcomm/app.env; set +a` followed by `/opt/mc-emcomm/_build/prod/rel/mc_emcomm/bin/mc_emcomm eval '<EXPR>'`. `eval` boots no Repo-backed supervision tree; work that needs the running node's processes uses `rpc` against the running release instead (`DEPLOY.md` § Runbook).

Confirm a deploy with `curl -s https://stage.monroecountyemcomm.org/healthz/version` (the pushed SHA) and `/healthz/ready` (`ready`). Inspect with `systemctl status app cloudflared-stage` and `journalctl -u app -n 200 --no-pager`. A SQL shell is opened from the droplet (the only trusted source) with `psql` using `DATABASE_URL` rewritten to the `postgres:` scheme plus `sslmode=verify-full&sslrootcert=$DATABASE_CA_CERT_FILE`.

### First administrator

Nothing in the deploy path seeds an admin (migrations create schema only; `priv/repo/seeds.exs` is dev-only). On a database where the user already registered and confirmed, evaluate `McEmcomm.Release.promote_admin("you@example.org")`. On an empty database, `DEPLOY.md` gives a script run with `rpc` against the running node that registers the user, creates the member profile, calls `promote_admin/1`, and emails a login link through Resend (which doubles as the mail smoke test).

`promote_admin/1` looks the user up by email, approves the account's member profile through `Members.ensure_approved/2` (an audit row, no email), and then calls `Accounts.promote_to_admin/1`. It returns `{:ok, user}`, `{:error, :not_found}` for an unknown email, or `{:error, :no_profile}` when the account has no member profile, and prints a message in each case. It is idempotent. Deactivating or rejecting a member clears the admin flag again. See [Membership and Accounts](../concepts/membership-and-accounts.md).

### Resetting two-factor authentication

For a member who lost both their authenticator and all eight recovery codes, verify identity out of band, then evaluate `McEmcomm.Release.disable_totp("you@example.org")`.

`disable_totp/1` is idempotent: it forgets the TOTP secret and deletes the recovery codes, but leaves existing sessions alone. The member logs in with a password or magic link and can re-enroll.

### Rotating the database credential

The application's database password lives only in `DATABASE_URL` in `app.env`. Rotation resets the `mc_emcomm` user's password in DigitalOcean (`doctl databases user reset <cluster-id> mc_emcomm`), reads the new password and the private host with `doctl`, rewrites `DATABASE_URL` by hand (`ecto://mc_emcomm:<percent-encoded password>@<private host>:25060/mc_emcomm_stage`), and restarts `app`. The app cannot reach the database between the reset and the restart, so do both back to back, then confirm `/healthz/ready`. Never print the password to a shared log or transcript. The CA certificate changes only if the cluster is rebuilt. The `doadmin` credential is not used by the app. `SPEC.md` §16 states the same requirements: the app connects as `mc_emcomm` to the private host over verified TLS, and rotation replaces `DATABASE_URL`.

### Backups and rebuilds

DigitalOcean takes daily backups of the managed cluster, kept seven days with point-in-time recovery; nothing in the repository schedules backups. A restore always creates a **new** cluster, so cutting over means adding the droplet to its trusted sources, checking `citext` and `postgis`, repointing `DATABASE_URL` and the CA file, and restarting `app`. The droplet holds no data that is not elsewhere. To replace it, run `provision.sh NEWNAME` with `DB_CLUSTER=mc-emcomm-stage-db BUCKET_NAME=mc-emcomm-stage` (otherwise it creates a second, empty cluster and bucket) plus the Resend and tunnel variables; it writes a fresh `app.env` against the existing database with a new `NEWNAME-app` bucket key, and replaces the cluster's trusted sources with the new droplet, which cuts the old one off at once. Optionally copy `SECRET_KEY_BASE` over to keep sessions, stop the old host's `cloudflared-stage` and `app`, run `git-push.sh NEWHOST`, then delete the old droplet, its `OLDNAME-fw` firewall and its `OLDNAME-app` key.

### Other operator actions

- Rotating the MCP static client secret means editing `app.env` and restarting `app`; existing Claude connections must reconnect.
- Revoking every MCP token immediately: `McEmcomm.Repo.update_all(McEmcomm.OAuth.Token, set: [revoked_at: DateTime.utc_now(:second)])` via `rpc` (not `eval`, which starts no Repo); each member then reconnects through consent. Per-member revocation is done by deactivating the membership.
- Upgrading the cluster's PostgreSQL major is done in place from the control panel or the DigitalOcean API (`doctl` cannot), which keeps host, credentials, CA and trusted sources. Before launch, a change to the migration history (such as the collapse into one baseline) is applied by starting the stage database over: stop `app`, delete and recreate `mc_emcomm_stage`, re-enable `citext`/`postgis` and `ALTER DATABASE mc_emcomm_stage OWNER TO mc_emcomm` as `doadmin` from the droplet (the `GRANT mc_emcomm TO doadmin` belongs to the cluster and survives), feeding the admin connection string to `psql` on stdin as `provision.sh` does, then redeploy (`git-push.sh HOST`, or `/opt/mc-emcomm/deploy/do/deploy.sh` on the droplet) and create the first administrator again. This deletes all stage data, including the administrator account.
- Rolling back a migration uses `McEmcomm.Release.rollback/2` (repo, version) from `eval`. Rolling back code is a force-push of an earlier commit to the deploy branch.
