---
type: architecture
title: System Overview
description: Entry point to the architecture of mc_emcomm, the Phoenix LiveView app behind the Monroe County EmComm site. Covers the McEmcomm and McEmcommWeb namespaces, domain contexts and their dependencies (including GPX routes, tactical call signs, the net logger and account merge), web pipelines, the supervision tree with its config-gated singletons, and the enforced technology constraints and dependency choices.
tags: [architecture, overview, supervision-tree, contexts, phoenix, otp, constraints, gpx, tactical-call-signs, dependencies]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-31T20:05:15.603Z
sources:
  - id: openwiki-source-6cad4b8eed1eda2e4658d2d0
    resource: repo://.credo.exs
  - id: openwiki-source-0bab16f7cc3ad7df249549d6
    resource: repo://config/config.exs
  - id: openwiki-source-623d21656e31ebf3d3869697
    resource: repo://config/runtime.exs
  - id: openwiki-source-fa15ffc6f9454a0d3c49d23a
    resource: repo://config/test.exs
  - id: openwiki-source-c3724d9f0b166a3da716cd2e
    resource: repo://deploy/do/bootstrap.sh
  - id: openwiki-source-2a2101abb0d68047b8e73cb5
    resource: repo://deploy/do/deploy.sh
  - id: openwiki-source-eabb0c8e9eb519517e5c57a6
    resource: repo://lib/mc_emcomm_web/active_net.ex
  - id: openwiki-source-19a2c4985d1527fe2ed36c0f
    resource: repo://lib/mc_emcomm_web/controllers/health_controller.ex
  - id: openwiki-source-dd8f2a5b6db98b770fc0a0b9
    resource: repo://lib/mc_emcomm_web/controllers/webhook_controller.ex
  - id: openwiki-source-35e7648cdfb7262dbe3eb892
    resource: repo://lib/mc_emcomm_web/endpoint.ex
  - id: openwiki-source-771dd8f0eb19700d2d8e532d
    resource: repo://lib/mc_emcomm_web/live/oauth_live/consent.ex
  - id: openwiki-source-1a58fc5a326fbcdb86ff6727
    resource: repo://lib/mc_emcomm_web/live/user_live/registration.ex
  - id: openwiki-source-b29ac08c20f8fb4276a27713
    resource: repo://lib/mc_emcomm_web/metrics_endpoint.ex
  - id: openwiki-source-c440261b7012131fce595b92
    resource: repo://lib/mc_emcomm_web/router.ex
  - id: openwiki-source-4f255826505d5fae0dd240c4
    resource: repo://lib/mc_emcomm/account_merge.ex
  - id: openwiki-source-8db048b7a0a03f19039a1932
    resource: repo://lib/mc_emcomm/application.ex
  - id: openwiki-source-dcb2d23172e2ad04ac2afd2e
    resource: repo://lib/mc_emcomm/aprs/client.ex
  - id: openwiki-source-ee512d084bc9f5d6b0c625fe
    resource: repo://lib/mc_emcomm/callsigns/cache.ex
  - id: openwiki-source-32c3c5b83ed615b5957ff1e0
    resource: repo://lib/mc_emcomm/gpx.ex
  - id: openwiki-source-104f0ba21569cec324200bc0
    resource: repo://lib/mc_emcomm/health/probe.ex
  - id: openwiki-source-3986d97a8a45bbb79e7791dd
    resource: repo://lib/mc_emcomm/mcp/rate_limiter.ex
  - id: openwiki-source-01012681a0a86179fa6e78e0
    resource: repo://lib/mc_emcomm/mcp/schema.ex
  - id: openwiki-source-68120bc981fe8db39036d319
    resource: repo://lib/mc_emcomm/members.ex
  - id: openwiki-source-5a0286e0f6077ec2d655fde6
    resource: repo://lib/mc_emcomm/members/license_sync.ex
  - id: openwiki-source-f876933f57c8d63be4dc43b4
    resource: repo://lib/mc_emcomm/net.ex
  - id: openwiki-source-25f42e13281012b464052142
    resource: repo://lib/mc_emcomm/oauth/client_metadata/http.ex
  - id: openwiki-source-44a1ee6ac714bb94da35c5b8
    resource: repo://lib/mc_emcomm/operations.ex
  - id: openwiki-source-954495f7a92f7ea3e08d6185
    resource: repo://lib/mc_emcomm/retention_scrubber.ex
  - id: openwiki-source-ed000add9b11fc12a00da059
    resource: repo://lib/mc_emcomm/sightings.ex
  - id: openwiki-source-e686eefac9f35141f04194ef
    resource: repo://lib/mc_emcomm/tactical_call_sign.ex
  - id: openwiki-source-47d02fca3524898d5aae2b3b
    resource: repo://LICENSE
  - id: openwiki-source-72b5d686f860ea86c8592080
    resource: repo://mise.toml
  - id: openwiki-source-19fbc20699a8fb92055ed928
    resource: repo://mix.exs
  - id: openwiki-source-c193d40a6466211099cf8338
    resource: repo://SPEC.md
  - id: openwiki-source-95033c4389f7f9e1917b79de
    resource: repo://test/project/dependencies_test.exs
  - id: openwiki-source-52ab31bc2ae057623128b58f
    resource: repo://test/project/pipeline_test.exs
generated: { by: "claude-code", at: "2026-12-31T20:05:15.603Z" }
---


# System Overview

`mc_emcomm` is the single Phoenix LiveView application (OTP app `:mc_emcomm`, root module `McEmcomm`) behind the Monroe County EmComm (ARES/RACES) website. It serves a public information site, an approved-member portal, an admin console, QR-driven asset sightings, a live net logger with APRS check-ins, and an MCP/OAuth connector. [SPEC.md](../../SPEC.md) records intent, permissions, and policy, and code comments cite it by section number. What the code states itself (columns, routes, tools, environment variables) is not repeated there and is held by [Project Checks](../testing/project-checks.md) instead.

This page is the entry point to the architecture section. Detail lives in [Web Layer and Routing](web-layer-and-routing.md), [Data Model and Persistence](data-model-and-persistence.md), [Permissions and Tiers](../concepts/permissions-and-tiers.md), and [Observability and Health](../operations/observability-and-health.md).

## Two top-level namespaces

| Namespace | Directory | Role |
|---|---|---|
| `McEmcomm` | `lib/mc_emcomm/` | Domain contexts, Ecto schemas, OTP processes. `lib/mc_emcomm.ex` is only a moduledoc placeholder. |
| `McEmcommWeb` | `lib/mc_emcomm_web/` | Endpoint, router, plugs, controllers, LiveViews, components, the MCP HTTP transport. |

`McEmcommWeb` (`lib/mc_emcomm_web.ex`) is the standard Phoenix macro entry point. `use McEmcommWeb, :live_view`, `:controller`, `:html` and the like inject common imports: Gettext, `CoreComponents`, `MapComponents`, `Layouts`, `JS` and verified routes (`~p`). Static assets are served only from the list in `static_paths/0`.

## Domain contexts

Each context is a plain module that owns its schemas and its `Repo` access. LiveViews, controllers and MCP tools call context functions rather than touching `Repo` themselves.

| Group | Contexts | What they own |
|---|---|---|
| Identity | `Accounts` (with `Accounts.Scope`), `AccountMerge` | Users, tokens, magic-link and password login, TOTP and recovery codes, multiple email addresses per user, merging one account into another. |
| Membership | `Members` | Member profile, QTH point, emergency contact, the pending/approved/rejected/inactive state machine and its audit trail, leadership positions and holders, the directory. |
| Training | `Capabilities`, `Courses`, `Certifications` | Admin catalogs plus per-member records, with evidence uploads. |
| Field operations | `Operations`, `Locations`, `Net`, `TacticalCallSign`, `Gpx`, `Aprs.*` | Operations with geofenced locations, RSVPs, attendance, planned tactical call signs, GPX-derived routes and ICS 205 radio plans. The default rally-point catalog. Net sessions and check-ins. The shared tactical call sign rules. The GPX parser. A single APRS-IS client and packet parser. |
| Communications | `Frequencies` | The ICS 217A frequency list that radio plans copy from (see [Frequencies and Radio Plans](../concepts/frequencies-and-radio-plans.md)). |
| Inventory | `Assets`, `Sightings` | Assets with a six-character public id. The three-update-point sighting lifecycle and its retention scrub. Sightings are tied to the logged-in account. |
| Content and files | `Content`, `Storage` (`Storage.Client` behaviour, `Storage.S3`) | Resource documents. Presigned access to the private S3-compatible bucket (DigitalOcean Spaces on stage). |
| Integrations | `Inbound`, `Mailer`, `Callsigns`, `OAuth.*`, `MCP.*` | Resend webhook dedupe. Outbound mail through Swoosh. Call-sign lookups in license records (callook.info and HamDB). The in-app OAuth 2.1 authorization server and the MCP protocol layer with its tool catalog. |
| Runtime support | `Health.Probe`, `RetentionScrubber`, `Release`, `PromEx` (plus `PromEx.MCPPlugin`) | Readiness, periodic retention tasks, release-time tasks, metrics. |

### How the domains relate

```mermaid
flowchart LR
  Accounts --> Members
  Members --> Training["Capabilities, Courses, Certifications"]
  Members --> Storage
  Operations --> Storage
  Sightings --> Members
  Sightings --> Operations
  Operations --> Gpx
  Operations --> Tactical["TacticalCallSign"]
  Net --> Operations
  Net --> Locations
  Net --> Members
  Net --> Tactical
  Aprs["Aprs.Client"] -->|"position reports"| Net
  Net -.->|"PubSub nets_changed"| Aprs
  MCP["MCP tools"] --> Members
  MCP --> Operations
  MCP --> Net
  OAuth --> Accounts
  MCP --> OAuth
  Merge["AccountMerge"] --> Accounts
  Merge --> Members
  Merge --> Operations
  Merge --> Net
  Merge --> Sightings
  Merge --> OAuth
  Merge --> Storage
```

Caption: dependency direction between the main contexts, simplified. A solid arrow means "calls", the dashed arrow is a PubSub message.

Points worth knowing:

- `Accounts` is the root of identity. A `Member` profile hangs off a user, and authorization is derived from both through `Accounts.Scope` (see [Permissions and Tiers](../concepts/permissions-and-tiers.md)).
- `Net` is the busiest integration point and owns the whole live-net domain: sessions, check-ins, net control, the tactical call sign rules for a net, "nearest stations" ranking, and applying APRS position reports. It reads `Locations` (rally points) and `Operations` (operation locations, used as geofence and check-in locations, and the planned tactical call signs). It matches check-ins to `Members` by call sign. It broadcasts on `McEmcomm.PubSub`, both per net session (`net_session:<id>`) and on a global `nets` topic, whose `{:nets_changed, reason}` messages fire for session start and end, keyword changes, operation assignment, check-in edits and check-outs, and APRS check-ins. A new manual or MCP check-in is broadcast only on the per-net topic, because it cannot change the APRS filter. Every change that depends on whether the net is on the air, who is on it, or which tactical call signs are taken runs under a lock on the net's row and works from that row, not from the caller's struct.
- **Tactical call signs** (SPEC.md §33) are free-text names such as "SAG1" that a station uses instead of its call sign. `McEmcomm.TacticalCallSign` holds the shared normalization (trim, collapse whitespace, 32-character cap, case-insensitive comparison). `Operations` stores the planned assignment per member (`OperationTacticalCallSign`). `Net` stores the live one on each check-in, enforces that one name belongs to one station on the air at a time, and has a new check-in inherit its last stint's name or the operation's plan. Assigning a net to an operation backfills stations that have none. The MCP tools `set_net_tactical_call_sign` and `set_op_tactical_call_sign` call these same context functions.
- **GPX routes** (SPEC.md §31): `McEmcomm.Gpx` is a pure parser on `saxy`'s SAX reader that returns routes (`trk`/`rte`) and waypoints (`wpt`) and never touches the database. `Operations.import_gpx/1` reads a `.gpx` attachment through `Storage`, replaces that attachment's stored `OperationRoute` lines in one transaction (simplified in PostGIS for the map) and returns waypoints without saving them. `Operations.import_waypoints/3` then turns the admin's chosen waypoints into operation locations. `Operations.read_waypoints/1` returns the same waypoints without redrawing the routes, for the MCP tools. See [GPX Routes](../concepts/gpx-routes.md).
- `Aprs.Client` is a consumer and producer around `Net`. It subscribes to the nets topic, rebuilds its server-side filter from `Net.aprs_filter_inputs/0` and feeds every position report to `Net.record_aprs_position/1`. With no active net it idles disconnected.
- `Sightings` records the logged-in account on every sighting. The sighting form asks for no identity: the submitter's own member profile is passed in by the caller, and `Operations` supplies the geofence match and attendance. See [Geofencing and Sightings](../concepts/geofencing-and-sightings.md).
- `AccountMerge` (SPEC.md §29) is the cross-cutting writer for merging two accounts of one person. `plan/2` describes the merge for the review page, and `merge/3` runs it in one transaction with the member profiles and then both account rows locked in id order. It moves or retires records across users and emails, member profiles and positions, net sessions and check-ins, operation attendance, RSVPs and tactical call signs, sightings, OAuth tokens and authorization codes, and removes replaced evidence objects from `Storage` after the commit. The survivor inherits approved standing and the admin flag, the other account is deactivated, and an account with two-factor authentication cannot be absorbed. See [Membership and Accounts](../concepts/membership-and-accounts.md).
- The `MCP.Tools.*` modules call existing context functions and re-check `Accounts.Scope` on every call. Business logic and authorization are not duplicated in the connector: the Credo check `McEmcomm.Credo.Boundaries` refuses `Repo` and `Ecto.Query` in `lib/mc_emcomm/mcp/`.
- Slow or failure-prone side effects (approval, invitation and new-member emails, Resend webhook persistence) run under `McEmcomm.TaskSupervisor`. A mail outage therefore cannot fail the request that triggered it (`Members`, `WebhookController`).

## Web layer

The request path is `McEmcommWeb.Endpoint` → `Router`, which splits traffic into pipelines (details in [Web Layer and Routing](web-layer-and-routing.md)):

- **`:browser`** serves the HTML site. It applies the session, CSRF protection, a per-request Content-Security-Policy nonce and `cache-control: no-store`, then loads the current scope. It feeds eight distinct `live_session` groups. `:public` is open. `:sighting` requires a logged-in account (any account, not only members) so each sighting records who made it. `:member`, `:profile` (`/app/profile` only, which a pending member may also open) and `:admin` use `MemberAuth` `on_mount` hooks. `:require_authenticated_user` and `:current_user` cover account pages. `/oauth/authorize` has its own `:oauth_consent` session. `ActiveNet` is mounted in all of them to keep the header's `@active_net` current.
- **`:mcp_api` / `:mcp_auth`** serve `/mcp` and the OAuth endpoints. They use JSON only, with no session and no CSRF. They go through `MCPCors`, an IP-keyed `MCPRateLimit`, and for `POST /mcp` also bearer `MCPAuth` and a token-keyed limiter. The connector is always on in every environment; there is no switch that disables it.
- **Signature-authenticated and unauthenticated routes:** `/webhooks/resend` is verified by `VerifyResendSignature`, which uses a body cached by `CacheRawBody`. `/healthz/*`, `/robots.txt` and `/sitemap.xml` need no session.
- **LiveDashboard** at `/dev/dashboard` requires an admin in every environment because it exposes the application environment.

The endpoint's only LiveView transport is WebSocket: `longpoll: false` is set as defense in depth for CVE-2026-32689. The router, endpoint and plug order are covered in the web layer page.

## Supervision tree

`McEmcomm.Application.start/2` first attaches OpenTelemetry handlers (`OpentelemetryPhoenix` with LiveView on the Bandit adapter, `OpentelemetryBandit`, `OpentelemetryEcto` for `[:mc_emcomm, :repo]`). It does this before any child starts so the first request is traced. It then starts a `:one_for_one` supervisor named `McEmcomm.Supervisor`. Children start in list order, so the always-on infrastructure is ready before the conditional singletons, and the HTTP listeners start last.

```mermaid
flowchart TD
  Sup["McEmcomm.Supervisor (one_for_one)"]
  Sup --> PromEx["McEmcomm.PromEx"]
  Sup --> Tel["McEmcommWeb.Telemetry (telemetry_poller)"]
  Sup --> Repo["McEmcomm.Repo"]
  Sup --> DNS["DNSCluster (ignored without a query)"]
  Sup --> PubSub["Phoenix.PubSub McEmcomm.PubSub"]
  Sup --> TaskSup["Task.Supervisor McEmcomm.TaskSupervisor"]
  Sup --> RL["MCP.RateLimiter (owns the ETS table)"]
  Sup --> CC["Callsigns.Cache (owns an ETS table)"]
  Sup -.-> Probe["Health.Probe (start_health_probe)"]
  Sup -.-> Scrub["RetentionScrubber (start_retention_scrubber)"]
  Sup -.-> Aprs["Aprs.Client (start_aprs_client)"]
  Sup --> Endpoint["McEmcommWeb.Endpoint (Bandit)"]
  Sup --> Metrics["Bandit on metrics_port serving MetricsEndpoint"]
```

Caption: children of `McEmcomm.Supervisor` in start order. Dashed edges are config-gated and default to on, but `config/test.exs` turns all three off.

### Always-on children

- **`PromEx`** and **`McEmcommWeb.Telemetry`** provide metrics. Telemetry is itself a small supervisor around `:telemetry_poller` that polls every 10 seconds.
- **`Repo`** is Ecto/Postgrex with the `geo_postgis` types registered through `McEmcomm.PostgrexTypes`.
- **`DNSCluster`** takes `:dns_cluster_query` (`DNS_CLUSTER_QUERY`) from the environment and is `:ignore` when unset. Nothing in the single-node DigitalOcean stage droplet sets it since `rel/env.sh.eex` (the Fly clustering hook) was removed.
- **`Phoenix.PubSub`** is named `McEmcomm.PubSub`. It carries net-session broadcasts and the global nets-changed topic, and the endpoint's `pubsub_server` points at it.
- **`Task.Supervisor`** is named `McEmcomm.TaskSupervisor`. It runs fire-and-forget work such as emails and webhook persistence.
- **`MCP.RateLimiter`** owns the node-local `:ets` table for the connector's fixed-window rate limiter. Counters are keyed by client IP on every connector route and also by token id on `POST /mcp`. It sweeps counters from past windows each minute. The table is in memory, so counters start empty after a restart. Pages reuse the same limiter with their own keys, for call-sign lookups (registration and license sync) and for the client metadata documents the consent screen reads.
- **`Callsigns.Cache`** owns the node-local `:ets` table of call signs already looked up, and sweeps expired entries hourly. See [Call-Sign License Lookup](../integrations/call-sign-lookup.md).
- **`McEmcommWeb.Endpoint`** is the public server. Bandit is wired in through `adapter: Bandit.PhoenixAdapter`.
- A **second Bandit listener** serves `McEmcommWeb.MetricsEndpoint` (`GET /metrics` via `PromEx.Plug`, everything else 404) on `:metrics_port` (default 9091). It is never exposed publicly; on the stage droplet the cloud firewall admits inbound SSH only and port 4000 is reached solely through the outbound Cloudflare Tunnel. PromEx's own Cowboy metrics server and Grafana integration are disabled in config.

### Config-gated children

Three singletons are included only when an application-env flag is truthy. Each flag defaults to `true` when unset, so production and dev run them, and `config/test.exs` sets all three to `false`:

| Child | Flag | What it does | Why it is off in test |
|---|---|---|---|
| `Health.Probe` | `:start_health_probe` | Runs `SELECT 1` on boot and every 10 s, caching the result in `:persistent_term`. `GET /healthz/ready` reads the cache without touching the pool. Readiness is `false` until the first success. | Its boot-time query would run before `test_helper.exs` flips the SQL sandbox to `:manual`, and the flip then kills its in-flight connection. Probe tests start their own process. |
| `RetentionScrubber` | `:start_retention_scrubber` | A GenServer on an hourly `Process.send_after` timer. It runs three tasks in turn: `Sightings.scrub_before/1` with a cutoff of `:sighting_raw_retention_days` (default 90), then `OAuth.AuthorizationCodes.purge_expired/0` and `OAuth.Tokens.purge_expired/0`. A task that fails is logged and stops neither the others nor the next run. | A periodic scrub from an unowned connection would race the sandbox. Tests call `Sightings.scrub_before/1` directly or start their own scrubber. |
| `Aprs.Client` | `:start_aprs_client` | The app's one receive-only APRS-IS TCP connection. It rebuilds its filter on `{:nets_changed, _}` (debounced 500 ms) and every 60 s. It reconnects with backoff and swallows database errors so a blip cannot crash-loop the supervisor. | It would open a real socket and query outside the sandbox. Client tests start their own instance against a fake server. |

Because the tree is `:one_for_one`, a crash in one child restarts only that child. One consequence is that `Aprs.Client` and the retention scrubber are plain supervised GenServers rather than a job queue, so they hold no durable job state.

`Aprs.Client` does not hold state about nets itself. It rebuilds its filter from the database on every refresh. The same position report can arrive more than once (a late digipeated copy, a beacon repeated unchanged), so `Net.record_aprs_position/1` is idempotent: each net is updated in its own transaction under a row lock on the session, and a repeat only rewrites the point already recorded. The stage deploy restarts a single app instance, so two instances do not normally run side by side.

## Technology constraints

These are deliberate. `SPEC.md` §2 states them, and most are enforced by Credo checks and by `test/project/dependencies_test.exs`, which refuses named packages (`httpoison`, `tesla`, `hackney`, `oban`, `quantum`, `svix`, the MCP and OAuth frameworks, and others) with the reason for each.

- **Stack:** Elixir 1.20.5 / OTP 29.2.1 (pinned in `mise.toml`, with CI and `deploy/do/bootstrap.sh` / `deploy/do/deploy.sh` on the same versions; there is no Dockerfile), Phoenix ~> 1.8.11, LiveView ~> 1.2.9, Ecto SQL with Postgrex, and PostgreSQL 18 with PostGIS and citext (on stage a DigitalOcean managed cluster reached over verified TLS). `geo` and `geo_postgis` supply geography types.
- **One web server, one HTTP client:** Bandit is the only web server, and the same dependency is used for the private metrics listener. `Req` is the only HTTP client, with one exception: `OAuth.ClientMetadata.HTTP` uses Mint directly, because it must connect to an address it has already checked and Req would keep a pool per host. `:httpoison`, `:tesla` and `:httpc` are forbidden. Swoosh uses `Swoosh.ApiClient.Req`, and `req_s3` builds on Req for S3 presigning. `hackney` is not a direct dependency. `mix.lock` names it only as an optional dependency of Swoosh.
- **Parsing dependencies are single-purpose:** `saxy` was added for GPX uploads and `McEmcomm.Gpx` is its only caller. It is a SAX parser with no DTD or external entity processing and no atoms created from element names, which matters because the file is an untrusted upload. `aprs` (2.x) is used only by `McEmcomm.Aprs.Packet`. `ua_inspector` and `hackney` are not dependencies: there is no user-agent parsing, and the sighting page requires login and records the account instead.
- **No background job framework:** there is no Oban. Periodic work must be a supervised GenServer or task on a timer, as `RetentionScrubber`, `Health.Probe` and `Aprs.Client` are.
- **No Node toolchain:** esbuild and Tailwind run from the Hex `esbuild` and `tailwind` packages (pinned versions in `config/config.exs`). `heroicons` and `daisyui` are fetched from GitHub as non-compiled sources, and Leaflet is vendored. Asset aliases are `assets.setup`, `assets.build` and `assets.deploy`.
- **No MCP or OAuth framework:** the MCP server at `/mcp` and the OAuth 2.1 authorization server behind it are hand-rolled on Plug and Phoenix. Frameworks such as `anubis_mcp`, Boruta or ExOauth2Provider are explicitly excluded. The server speaks MCP revision 2026-07-28 only (stateless, no sessions, no SSE). Input validation uses the hand-written `MCP.Schema` subset. If full JSON Schema validation is ever needed, `jsv` is the single approved dependency, and `ex_json_schema` must not be used.
- **License:** the project is GPL-3.0 (`LICENSE`). Every Hex dependency must be MIT, Apache-2.0, BSD, ISC, or GPL-3.0 compatible GPL (`GPL-2.0-or-later` or any GPL-3.0 form); `test/project/dependencies_test.exs` reads each package's metadata. GPL-2.0-only cannot be combined with GPL-3.0, and AGPL is left out because it reaches software that is only served over a network. `aprs` is the GPL-3.0-or-later one. Webhook signature verification is likewise manual by design, with no `svix` dependency, and minimizing third-party dependencies is a stated goal.
- **WebSocket-only LiveView:** long polling is disabled on the endpoint, and the client configures no long-poll fallback.
- **No third-party login:** the OAuth server exists solely to issue tokens for the MCP connector. There is no OAuth/OIDC login provider.
- **Releases:** `opentelemetry_exporter` is marked `:permanent` and `opentelemetry` `:temporary`, so the exporter outlives the SDK on shutdown. Migrations run in production only through `McEmcomm.Release.migrate/0`, under the expand-contract rules in CONTRIBUTING.md, because old and new code run against one database during a deploy (the stage `deploy.sh` migrates before restarting the running release).

## Configuration surface

`config/config.exs` sets static defaults: the Bandit adapter, error formats, the `McEmcomm.Accounts.Scope` scope definition, the Resend mailer through Swoosh, the PromEx settings, the metrics port, and `:mcp` defaults (token TTLs of 900 s access, 30 days refresh and 60 s auth code, plus a rate limit of 120 per minute, and allowed redirect URIs and origins for claude.ai and claude.com). Environment-specific files are imported last. `config/runtime.exs` reads secrets and operator settings from the environment, including `DATABASE_URL`, `SECRET_KEY_BASE`, `MC_EMCOMM_*` variables, the APRS settings, OTLP export when `OTEL_EXPORTER_OTLP_ENDPOINT` is set, and the MCP connector settings (resource URL, issuer, TTLs, rate limit, optional static client); there is no setting that turns the connector off. The test environment does not read the MCP variables from the environment. `config/test.exs` is authoritative there.

## Tests that anchor this architecture

- The three gated processes have dedicated tests that start their own instances (`test/mc_emcomm/health`, `test/mc_emcomm/retention_scrubber_test.exs`, `test/mc_emcomm/aprs`). The suite relies on those tests rather than on the application tree for coverage.
- `mix test` runs `ecto.create` and `ecto.migrate` first, uses the Ecto SQL sandbox with `Mox` stand-ins for the real bucket, the call-sign services and client metadata fetches, and a Swoosh test adapter in place of Resend. CI enforces 90% coverage (`mix test --cover`).
- `mix precommit` (format, unused-deps check, warnings-as-errors compile, `credo --strict`, tests) is the quality gate. `mix prepush` adds audits, Sobelow, the `@AGENTS.md` bridge check, coverage and Dialyzer.

## Where to go next

- Routing, pipelines and plugs in depth: [Web Layer and Routing](web-layer-and-routing.md).
- Tables, migrations and expand-contract: [Data Model and Persistence](data-model-and-persistence.md).
- Frequency list and radio plans: [Frequencies and Radio Plans](../concepts/frequencies-and-radio-plans.md).
- Live nets, check-ins and APRS: [Net Logger](../concepts/net-logger.md). GPX route import: [GPX Routes](../concepts/gpx-routes.md).
- Who can do what: [Permissions and Tiers](../concepts/permissions-and-tiers.md).
- Health, metrics and tracing: [Observability and Health](../operations/observability-and-health.md).
