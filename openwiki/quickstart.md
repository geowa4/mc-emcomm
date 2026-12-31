---
type: quickstart
title: Quickstart
description: Entry point for mc_emcomm, the Monroe County EmComm Phoenix LiveView portal. Covers what the app is, the commands to run and test it, the non-negotiable rules, and a task-to-page routing map into the wiki.
tags: [quickstart, onboarding, phoenix, liveview, commands, routing-map]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-31T20:05:15.603Z
sources:
  - id: openwiki-source-8037e2358a2c4f9b2c722a11
    resource: repo://AGENTS.md
  - id: openwiki-source-91b4cf076019f5e7fc6dbce5
    resource: repo://config/dev.exs
  - id: openwiki-source-623d21656e31ebf3d3869697
    resource: repo://config/runtime.exs
  - id: openwiki-source-f317ee207e1653d2033c81a4
    resource: repo://CONTRIBUTING.md
  - id: openwiki-source-e25c4cd9f03179288b97c35b
    resource: repo://credo/safe_migration.ex
  - id: openwiki-source-2f8a875800aaff407efad163
    resource: repo://credo/user_email_lookup.ex
  - id: openwiki-source-1a6effb048d19cdd34576d31
    resource: repo://DEPLOY.md
  - id: openwiki-source-2a2101abb0d68047b8e73cb5
    resource: repo://deploy/do/deploy.sh
  - id: openwiki-source-ba3e6289243cb705a2033dae
    resource: repo://lib/mc_emcomm_web/live/admin_live/member_index.ex
  - id: openwiki-source-c9827791916554caceac2b93
    resource: repo://lib/mc_emcomm_web/live/app_live/profile.ex
  - id: openwiki-source-0f243c1a2a57ae93a8bc63fe
    resource: repo://lib/mc_emcomm_web/live/operation_live/show.ex
  - id: openwiki-source-787fce8939160df205e10e29
    resource: repo://lib/mc_emcomm_web/plugs/record_sighting.ex
  - id: openwiki-source-c440261b7012131fce595b92
    resource: repo://lib/mc_emcomm_web/router.ex
  - id: openwiki-source-8db048b7a0a03f19039a1932
    resource: repo://lib/mc_emcomm/application.ex
  - id: openwiki-source-0cd7d01eecd5385fcd454e48
    resource: repo://lib/mc_emcomm/mcp/tools/record_op_attendance.ex
  - id: openwiki-source-f0afe76aa9dbdb89f1e3f95f
    resource: repo://lib/mc_emcomm/mcp/tools/registry.ex
  - id: openwiki-source-5a0286e0f6077ec2d655fde6
    resource: repo://lib/mc_emcomm/members/license_sync.ex
  - id: openwiki-source-47d02fca3524898d5aae2b3b
    resource: repo://LICENSE
  - id: openwiki-source-72b5d686f860ea86c8592080
    resource: repo://mise.toml
  - id: openwiki-source-19fbc20699a8fb92055ed928
    resource: repo://mix.exs
  - id: openwiki-source-c193d40a6466211099cf8338
    resource: repo://SPEC.md
  - id: openwiki-source-92963c5f6983e09757957fff
    resource: repo://test/deploy_workflow_test.exs
  - id: openwiki-source-e59349c9483699dbaa56c7a3
    resource: repo://test/mc_emcomm_web/route_policy_test.exs
  - id: openwiki-source-95033c4389f7f9e1917b79de
    resource: repo://test/project/dependencies_test.exs
generated: { by: "claude-code", at: "2026-12-31T20:05:15.603Z" }
---

# Quickstart

## What mc_emcomm is

`mc_emcomm` is the website and member portal for **Monroe County EmComm**, a volunteer amateur-radio emergency-communications group (ARES/RACES) in Monroe County, NY. It is a single production-shaped Elixir 1.20.5 / Erlang OTP 29.2.1 application: Phoenix 1.8 with LiveView, Ecto on PostgreSQL 18 with PostGIS, served by Bandit. The stage instance runs on a DigitalOcean droplet (managed PostgreSQL, a Spaces bucket for files) behind a Cloudflare Tunnel and is deployed manually (`deploy/do/`, `DEPLOY.md`); the earlier Fly.io and Sprite deployments have been removed. There is no Node build for assets (esbuild and Tailwind run as Mix tools).

Three audiences use it, and the route tree in `lib/mc_emcomm_web/router.ex` is organised around them:

| Tier | Where | What it gets |
|---|---|---|
| Public | `/`, `/about`, `/training`, `/resources`, `/calendar`, `/donations`, `/operations` | Group info and public operations; never member PII |
| Member | `/app/*` | Profile (pending members too), directory, operations with RSVPs, frequency list and radio plans, equipment inventory, live net logger |
| Admin | `/admin/*` | Membership approval, catalogs, operations, inventory, documents |
| Claude | `/mcp` plus `/oauth/*` | A hand-rolled MCP connector and OAuth 2.1 server acting as the signed-in member; its tools cover nets, operations, membership and leadership positions, profiles and the directory, equipment and catalogs |

Equipment QR codes open a sighting page (`/a/:public_id/s`) that requires login, records which account scanned it, and can turn a member's in-geofence scan into attendance automatically.

## Run it

```bash
mise install          # Erlang/OTP 29.2.1 + Elixir 1.20.5 (pinned in mise.toml;
                      # it also pins Node, used only by the OpenWiki tasks)
mix dev.server        # one command: podman containers, DB create/migrate/seed,
                      # then mix phx.server with S3Mock env
```

- `mix dev.server` is the everyday entry point. Pieces by hand: `mix podman.up` / `mix podman.down` (PostGIS + S3Mock containers; `down` also deletes the local DB volume), `mix setup`, `mix ecto.setup`, `mix ecto.reset`, `mix phx.server`.
- The `mix.exs` aliases: `setup` = `deps.get`, `ecto.setup`, `assets.setup`, `assets.build`; `ecto.setup` = `ecto.create`, `ecto.migrate`, run `priv/repo/seeds.exs`; `ecto.reset` = `ecto.drop` then `ecto.setup`; `mix test` first creates and migrates the test DB; `assets.build` / `assets.deploy` run Tailwind and esbuild (deploy minifies and runs `phx.digest`); `audit` runs `hex.audit` then `deps.audit`.
- `mix dev.server` order of operations: `mix podman.up`, create and migrate the database, then `mix phx.server` with the S3Mock environment defaulted (variables you already exported win); the seeds run once the server is up. `mix setup` / `mix ecto.setup` on their own need the containers already running.
- **Plain Postgres will not work.** The first migration creates the `postgis` extension and the app uses `geography(Point,4326)` columns with `ST_DWithin`/`ST_Distance`. Local, CI and stage all use PostgreSQL 18; the default connection is `postgres`/`postgres` on `localhost:5432`.
- The PostGIS container (`postgis/postgis:18-3.7-alpine`) is pinned to `--platform linux/amd64` because the image has no arm64 build, so it runs under emulation on Apple Silicon. Its volume mounts at `/var/lib/postgresql`; a volume left over from an older PostgreSQL major will not start, so recreate it with `mix podman.down` then `mix podman.up` (this deletes the local database). If port 5432 is taken, publish the container elsewhere and `export PGPORT` to match.
- Uploads: presigning raises unless `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY` are set. Without `AWS_ENDPOINT_URL_S3` the URLs point at AWS, and `BUCKET_NAME` defaults to `mc-emcomm-dev` in dev (it is required in prod, `config/runtime.exs`). Everything else works without them. `mix dev.server` points all of them at S3Mock, which does not validate signatures or enforce POST-policy conditions such as the `content-length-range` cap; its store is wiped when the container stops. Tests never touch real storage.
- Seeds (`priv/repo/seeds.exs`, idempotent) create an admin account, members across leadership positions, the four quadrant rally-point locations, catalogs, a sample frequency list, two operations and sample assets, and print the admin login. Dev-only extras: Tidewave MCP at `http://localhost:4000/tidewave/mcp`, `/dev/mailbox`, `/dev/dashboard` (admin login required).
- The MCP connector is always on, in every environment; there is no switch to turn it off.

### Updating the wiki itself

The wiki in `openwiki/` is generated. The CLI version is pinned by `tools/openwiki/package.json` and its lockfile, and `.github/workflows/openwiki-update.yml` runs the same mise tasks, so local and CI runs use one version:

- `mise run openwiki:update` updates the wiki (needs a configured model provider).
- `mise run openwiki:export` regenerates `docs/`, the published static site.

To change the version, run `npm install --save-exact openwiki@X.Y.Z` in `tools/openwiki` and commit both files. A coding agent's own OpenWiki plugin is installed separately and should be pinned to the same version. See [Dev Environment](operations/dev-environment.md) and [CI and Deployment Guards](operations/ci-and-deploy-pipeline.md).

Full setup and containers: [Dev Environment](operations/dev-environment.md).

## Test and gate

1. **Narrowest test first.** Reproduce with `mix test path/to/test.exs:42` (also `mix test path/to/test.exs`, `mix test --failed`).
2. **Then run `mix precommit`** and fix everything it reports. `AGENTS.md` deliberately does not list the steps; the `precommit` alias in `mix.exs` is the definition: `format --check-formatted`, `deps.unlock --check-unused`, `compile --warnings-as-errors`, `credo --strict`, then `test`.
3. **Dialyzer runs in CI and in `mix prepush`** (its own job in `.github/workflows/ci.yml`); it is not part of `precommit`. `mix prepush` (the `prepush.ci` alias in `mix.exs`, per `CONTRIBUTING.md`) mirrors all of CI locally (dependency audits, sobelow, the `CLAUDE.md` bridge check, `test --cover`, dialyzer), and is wired to `git push` through `git config core.hooksPath .githooks`.
4. Coverage threshold is 90% (`mix test --cover`, enforced in CI). `test_coverage` in `mix.exs` ignores dev tooling (`mix podman.*`, `dev.server`), the release migrator, test-support modules, the real `McEmcomm.Storage.S3` and `McEmcomm.Callsigns.HTTP` clients (tests use Mox mocks) and the generated `PostgrexTypes`.
5. The project's conventions are part of the gate: seven Credo checks of its own (`MC0001` to `MC0007`) and a set of contract tests. A failure says what to do instead, and `mix credo explain MC0004` prints the reasoning. See [Project Checks](testing/project-checks.md).

Tests use ExUnit, the Ecto SQL Sandbox (`async: true` only when no mutable global state is shared), `Phoenix.LiveViewTest`, PhoenixTest and Mox. Assert on element IDs you added to templates (`element/2`, `has_element?/2`), never raw HTML. See [Test Strategy](testing/test-strategy.md).

## Non-negotiable rules

Most of these fail `mix precommit` when broken. A request does not override a MUST in `SPEC.md`: say which one it runs into and leave reversing it to the maintainer.

- **Schema changes are expand-contract.** A deploy migrates before it restarts the app, so the old release runs against the new schema until the restart (`deploy/do/deploy.sh`): an additive migration may ship with the code that uses it, and anything that removes, renames or tightens waits for a later deploy. Indexes are concurrent (`@disable_ddl_transaction true`, `@disable_migration_lock true`); CHECK constraints go in `NOT VALID` first (`MC0004`). Prod migrates only via `McEmcomm.Release.migrate/0`. The history starts with one baseline migration (the pre-launch history was collapsed into it), and the ones after it follow these rules; databases from before the collapse are recreated, not upgraded. Read [Database Migrations](workflows/database-migrations.md) before touching any schema.
- **Programmatic fields stay out of `cast/3`** (`MC0003`). Fields such as `user_id` are set explicitly on the struct.
- **Check and write under one lock.** A decision that depends on a row's current state (a net on the air, a member's status, a one-time code) is made from the locked row, not from the struct the page holds. `McEmcomm.RaceCase` tests two real connections at once.
- **Auth.** Magic-link and password login are both first-class, and login is required at confirmation as pre-stuffing defense. Login-challenge TOTP codes are verified only in `UserSessionController.verify_two_factor/2`; the one code a LiveView checks is the enrollment confirmation. Wrong codes lock per account and login method, never recovery codes. Look users up with `Accounts.get_user_by_email/1`, never `Repo.get_by(User, email: ...)` (`MC0002`); account merge never absorbs an account that has 2FA on. See [Membership and Accounts](concepts/membership-and-accounts.md).
- **Webhook signatures are verified by hand** (Svix scheme) with no `svix` dependency; do not add one. See [Resend and Webhooks](integrations/resend-email-and-webhooks.md).
- **MCP is hand-rolled** on Plug/Phoenix. Do not add an MCP or OAuth framework or a switch that turns the connector off. The server speaks MCP revision 2026-07-28 only (stateless, no `initialize`, no sessions, no SSE, no legacy fallback). Tools call existing context functions and re-check `McEmcomm.Accounts.Scope` on every call. Tokens, codes, client secrets and PKCE verifiers are never logged or returned and are stored SHA-256-hashed.
- **HTTP client is `Req`** (never `:httpoison`, `:tesla`, `:httpc`; `MC0001`). The one exception is the client metadata fetcher, which uses Mint.
- **Licenses.** The project is GPL-3.0. Dependencies must be MIT, Apache-2.0, BSD, ISC or GPL-3.0 compatible GPL (`test/project/dependencies_test.exs`).
- **Secrets never get committed.** Runtime config comes from env vars in `config/runtime.exs`. Absolute URLs (emails, canonical links, sitemap, QR codes) derive from `PHX_HOST` / `MC_EMCOMM_QR_BASE_URL`, never the request.
- **Privacy.** Member PII never renders on public routes; raw sighting telemetry is admin-only, enforced at the query layer as well as in templates, and scrubbed after the retention period. Members see a sighting submitter's email and call sign only while that submitter is approved.
- **Deploys are manual.** Merging to trunk ships nothing; the `deploy-stage` skill pushes to the stage droplet with `deploy/do/git-push.sh HOST`, and only when the user asks for a deploy. No workflow may deploy automatically (`test/deploy_workflow_test.exs`), and `test/deploy_scripts_test.exs` lints the deploy scripts. The app must run continuously because the health probe, PromEx, scrubber and APRS client are in-process.
- **Client IP.** Derive visitor addresses only through `McEmcommWeb.ClientIP`; it trusts `CF-Connecting-IP` only from a loopback peer (the tunnel). See [Security Hardening](concepts/security-hardening.md).
- Commits are focused and imperative; never commit `_build`, `deps`, generated artifacts or secrets. `mix sync` (dev/test only) fetches and rebases the current branch onto origin's default branch and leaves a conflicting rebase in progress for you to resolve; the task then fails.

## How the app is wired (30-second model)

`McEmcomm.Application` starts a `:one_for_one` supervisor: PromEx, telemetry, `Repo`, DNSCluster, `Phoenix.PubSub`, `McEmcomm.TaskSupervisor`, the MCP `RateLimiter` and `Callsigns.Cache` (each owns an ETS table), then three config-gated children (`Health.Probe`, `RetentionScrubber`, `Aprs.Client`), then the `Endpoint` and a separate private Bandit listener for Prometheus metrics. The three gated children are disabled in test by `start_health_probe`, `start_retention_scrubber` and `start_aprs_client` because they would query outside the SQL sandbox or open a real socket; tests that need them start their own.

`McEmcommWeb.Router` defines these pipelines and `live_session`s:

- `:browser` (session, CSRF, per-request CSP nonce, `cache-control: no-store`, current scope) feeds the `:public`, `:sighting`, `:member`, `:profile`, `:admin`, `:oauth_consent`, `:require_authenticated_user` and `:current_user` live_sessions. `/app` and `/admin` are gated by the `MemberAuth` `:require_member` / `:require_profile` / `:require_admin` on_mount hooks on top of the HTTP-level `require_authenticated_user` plug.
- `:sighting` adds `x-robots-tag: noindex`, then `require_authenticated_user`, then the `RecordSighting` plug on `/a/:public_id/s`, so an anonymous scan is sent to log in and records nothing.
- `:mcp_api` (CORS, per-IP rate limit; no session, no CSRF) serves `.well-known`, `/oauth/register|token|revoke`; `:mcp_auth` adds bearer auth and a per-token limiter for `POST /mcp`.
- `:resend_webhook` verifies the signature for `POST /webhooks/resend`.
- `/healthz/*`, `/robots.txt`, `/sitemap.xml` have no session. `/dev/dashboard` is behind admin auth in every environment.

## Task routing map

| I want to… | Read |
|---|---|
| **Carry out a procedure** (deploy, provision, stage database, accounts, secrets, run the app, try the connector) | The skill in `.claude/skills/` that owns it; [Agent Skills](workflows/agent-skills.md) maps them |
| Understand the overall layout, contexts and supervision tree | [System Overview](architecture/system-overview.md) |
| **Add a LiveView or route** | [Adding a LiveView or Route](workflows/adding-a-liveview-or-route.md), then [Web Layer and Routing](architecture/web-layer-and-routing.md) |
| **Change a schema or write a migration** | [Database Migrations](workflows/database-migrations.md), [Data Model and Persistence](architecture/data-model-and-persistence.md) |
| **Touch auth, 2FA, sessions, tiers** | [Permissions and Tiers](concepts/permissions-and-tiers.md), [Membership and Accounts](concepts/membership-and-accounts.md), [Security Hardening](concepts/security-hardening.md) |
| **Add or change an MCP tool** | [Adding an MCP Tool](workflows/adding-an-mcp-tool.md), [MCP Connector](integrations/mcp-connector.md), [MCP Testing](testing/mcp-testing.md) |
| Understand how Claude connects (OAuth) | [MCP Authorization Flow](workflows/mcp-authorization-flow.md), [OAuth Server](integrations/oauth-authorization-server.md) |
| **Deploy to stage (DigitalOcean droplet, managed PostgreSQL, Spaces, Cloudflare Tunnel), or configure env vars** | [Deployment and Configuration](operations/deployment-and-configuration.md), [CI and Deployment Guards](operations/ci-and-deploy-pipeline.md) |
| **Debug a net** (check-ins, PubSub, APRS) | [Net Logger](concepts/net-logger.md), [Running a Net](workflows/net-logging-and-aprs.md), [APRS-IS Integration](integrations/aprs-is.md) |
| Run or correct a net from Claude (net control, check-out, editing check-ins, past nets) | [MCP Connector](integrations/mcp-connector.md#net-logger-tools), [Net Logger](concepts/net-logger.md) |
| **Call-sign lookups** (callook.info, HamDB: profile sync, net page, registration hint) | [Call-Sign License Lookup](integrations/call-sign-lookup.md) |
| **Sync a profile with license records** (propose, then accept: `/app/profile`, `/admin/members`, and the MCP tools `propose_my_sync` / `accept_my_sync` and `propose_member_sync` / `accept_member_sync`) | [Call-Sign License Lookup](integrations/call-sign-lookup.md) |
| **Record another member's attendance as an administrator** (the operation page, or `record_op_attendance`) | [Operations and RSVPs](concepts/operations-and-rsvps.md) |
| Debug a QR scan or attendance | [Geofencing and Sightings](concepts/geofencing-and-sightings.md), [QR Sighting Flow](workflows/qr-sighting-flow.md) |
| Work on operations, RSVPs, locations | [Operations and RSVPs](concepts/operations-and-rsvps.md) |
| **Frequencies and radio plans** (ICS 217A list, ICS 205 per operation, printing) | [Frequencies and Radio Plans](concepts/frequencies-and-radio-plans.md) |
| **GPX routes**: a `.gpx` operation attachment becoming map lines and waypoint suggestions, `list_op_routes`, `list_op_waypoints`, `import_op_waypoints` | [GPX Routes on Operations](concepts/gpx-routes.md), then [Storage and Uploads](architecture/storage-and-uploads.md) and [Maps and Client Hooks](architecture/maps-and-client-hooks.md) |
| **Tactical call signs or "nearest to" stations** (net page, operation page, `nearest_stations` MCP tool) | [Tactical Call Signs and Nearest Stations](concepts/tactical-call-signs-and-nearest-stations.md), then [Net Logger](concepts/net-logger.md) |
| Edit catalogs, documents, public copy, SEO | [Catalogs and Content](concepts/catalogs-and-content.md) |
| Registration, approval, invites | [Member Onboarding](workflows/member-onboarding-and-approval.md) |
| Maps, Leaflet, JS hooks | [Maps and Client Hooks](architecture/maps-and-client-hooks.md) |
| File uploads, S3-compatible storage, Mox storage stub | [Storage and Uploads](architecture/storage-and-uploads.md) |
| Email delivery or inbound webhooks | [Resend Email and Webhooks](integrations/resend-email-and-webhooks.md) |
| Health, metrics, tracing, logs | [Observability and Health](operations/observability-and-health.md) |
| Data retention, what is public vs admin | [Privacy and Retention](operations/privacy-and-retention.md) |
| Set up my machine, or update/export the OpenWiki (`mise run openwiki:*`) | [Dev Environment](operations/dev-environment.md) |
| Write or locate tests | [Test Strategy](testing/test-strategy.md) |
| **Understand a failing `MC000x` check or contract test, or add a convention** | [Project Checks](testing/project-checks.md) |
| Ship any change end to end | [Change Checklist](workflows/change-checklist.md) |

## Source-of-truth documents

`SPEC.md` records intent, permissions, and policy, and leaves columns, routes, tools and environment variables to the code (MCP is §28, multi-email §29, GPX routes §31, nearest stations §32, tactical call signs §33, call-sign lookup §34, frequencies and radio plans §35); `CONTRIBUTING.md` holds setup (including the OpenWiki tasks), testing, migration policy, inbound webhooks, MCP, configuration and privacy detail; `DEPLOY.md` is the reference for the DigitalOcean stage (resources, file locations, database TLS, systemd units, Cloudflare Tunnel, Spaces, Resend). Step-by-step procedures are skills in `.claude/skills/`, also linked from `.agents/skills/`.

`AGENTS.md` is the always-loaded agent file. It is kept to what no check can express, and has two parts:

1. **Hand-written rules**: run `mix precommit`, the decisions a request does not override, and where the other documents are. Prefer adding a check to adding a line here.
2. **An OpenWiki block** between `<!-- OPENWIKI:START -->` and `<!-- OPENWIKI:END -->`. It makes the wiki optional just-in-time context: use `openwiki_search` / `openwiki_read` when available, otherwise read this page and follow its links. Source and tests stay authoritative.

Source and tests are authoritative when they disagree with prose. `test/project/docs_test.exs` keeps the documents honest: every section, function, element id and `MC_EMCOMM_` variable they name must exist, in the skills as well.
