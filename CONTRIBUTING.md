# CONTRIBUTING.md

Contributor reference for humans and coding agents.

## Setup

- Toolchain: Erlang/OTP 29.2 and Elixir 1.20.5-otp-29 (pinned in `mise.toml`; `mise install`).
  `mise.toml` also pins Node, used only for the OpenWiki tasks below.
- Install and set up everything: `mix setup` (deps, database create/migrate/seed,
  assets). Requires the containers below to be running.
- Run everything for local dev in one command: `mix dev.server` — containers
  (`mix podman.up`), create and migrate, then `mix phx.server` with the
  S3Mock storage environment defaulted (already exported variables win); the
  seeds run once the server is up. The rest of this section describes what that runs
  and how to do each piece by hand.
- Database: PostGIS-enabled PostgreSQL 18 with `postgres`/`postgres` on
  `localhost:5432` (config's default). Plain Postgres will not run this app:
  the first migration creates the `postgis` extension, and the app stores
  `geography(Point,4326)` columns and geofence-matches with
  `ST_DWithin`/`ST_Distance`. `mix podman.up` runs it with podman together
  with S3Mock (below); `mix podman.down` removes both containers and the
  `mc-emcomm-pgdata` volume, deleting the local database. The official
  `postgis/postgis` image has no arm64 build, so the task pins
  `--platform linux/amd64` and it runs under emulation on Apple Silicon.
  By hand:

      podman run -d --name mc-emcomm-pg --platform linux/amd64 \
        -e POSTGRES_PASSWORD=postgres -p 5432:5432 \
        -v mc-emcomm-pgdata:/var/lib/postgresql postgis/postgis:18-3.7-alpine

  The volume mounts at `/var/lib/postgresql`, not `.../data`: PostgreSQL 18
  images keep their data in a versioned subdirectory. A volume left from an
  older major will not start under 18; recreate it with `mix podman.down`
  then `mix podman.up` (this deletes the local database). CI runs the same
  versions via its `postgis/postgis:18-3.7` service container, and stage
  runs PostgreSQL 18 (the newest DigitalOcean offers). If 5432 is taken — say, by a host-installed Postgres — publish
  the container on another port and `export PGPORT` to match, once per shell.
- Uploads: presigning raises unless `AWS_ACCESS_KEY_ID` and
  `AWS_SECRET_ACCESS_KEY` are set; without `AWS_ENDPOINT_URL_S3` the URLs point
  at AWS, and `BUCKET_NAME` defaults to `mc-emcomm-dev` in dev (it is required
  in prod). Browsing everything else works without any of them. Locally, [S3Mock](https://github.com/adobe/S3Mock)
  covers every operation the app performs (presigned POST form, presigned
  GET, presigned DELETE, and the signed server-side copy used when an
  operation is copied) with path-style URLs. `mix podman.up`
  starts it and `mix dev.server` exports the matching environment; by hand:

      podman run -d --name mc-emcomm-s3 -p 9090:9090 \
        -e COM_ADOBE_TESTING_S3MOCK_STORE_INITIAL_BUCKETS=mc-emcomm-dev \
        -t adobe/s3mock

      AWS_ACCESS_KEY_ID=s3mock AWS_SECRET_ACCESS_KEY=s3mock AWS_REGION=us-east-1 \
        AWS_ENDPOINT_URL_S3=http://localhost:9090 BUCKET_NAME=mc-emcomm-dev \
        mix phx.server

  Two things S3Mock does not do: validate signatures (any credentials pass),
  or enforce POST policy conditions — an upload over the presign's
  `content-length-range` cap is accepted where a real bucket enforcing the
  policy rejects it with 400.
  Its store lives in the container's tmpdir and is wiped when it stops.
  Tests never touch real storage: `McEmcomm.Storage` dispatches to
  `McEmcomm.StorageMock` in test (`config/test.exs`), so `ReqS3` is never
  called.
- Create/migrate/seed the database: `mix ecto.setup`. The seeds
  (`mix run priv/repo/seeds.exs`, idempotent — safe to re-run) create an
  admin account, members across leadership positions (with QTH points), the
  four quadrant rally-point default locations (NW/NE/SW/SE), the capabilities/
  courses/certifications catalogs, two operations (single- and multi-location),
  and a few sample assets. The seed output prints the admin login.
- Drop and recreate the database: `mix ecto.reset`
- Run the app: `mix phx.server` (or `iex -S mix phx.server`)
- Quality gate: `mix precommit` (steps defined by the alias in `mix.exs`).
  Dialyzer runs in CI and in `mix prepush`; run `mix dialyzer` on its own only
  when investigating a CI failure.
- Full CI mirror: `mix prepush` runs everything CI runs — `precommit` plus the
  dependency audits, sobelow, coverage, and dialyzer (steps defined by the alias
  in `mix.exs`; a test keeps it in sync with `.github/workflows/ci.yml`).
- Git hooks (pre-commit: format + credo; pre-push: `mix prepush`):
  `git config core.hooksPath .githooks`
- Catch up with origin: `mix sync` fetches and rebases the current branch onto
  origin's default branch (in `dev/`, dev/test only). A conflicting rebase is
  left in progress for you to resolve and the task fails.
- Tidewave MCP for coding agents (dev only): `claude mcp add --transport http tidewave http://127.0.0.1:4000/tidewave/mcp`

### OpenWiki

The wiki in `openwiki/` is generated. `tools/openwiki/package.json` and its
lockfile pin the CLI, and `.github/workflows/openwiki-update.yml` runs the same
mise tasks, so local and CI runs use one version:

- `mise run openwiki:update` updates the wiki (needs a configured model provider).
- `mise run openwiki:export` regenerates `docs/`, the published static site.

To change the version, run `npm install --save-exact openwiki@X.Y.Z` in
`tools/openwiki` and commit both files. A coding agent's own OpenWiki plugin is
installed separately; pin it to the same version, for example
`pi install npm:openwiki@X.Y.Z`.

## Project checks

Conventions are enforced, not documented:

- `credo/*.ex` holds the project's Credo checks (`MC0001`–`MC0007`), configured in
  `.credo.exs`. `mix credo explain <id>` prints a check's reasoning and the
  accepted alternative. A justified exception is a
  `# credo:disable-for-next-line` with its reason.
- `test/project/` keeps files that must agree in agreement: dependencies and their
  licenses, toolchain pins, the local gate and CI, the documents and the code, and
  the skills in `.claude/skills` and their links in `.agents/skills`.
- `test/mc_emcomm/schema_contract_test.exs`, `test/mc_emcomm/mcp/tool_catalog_test.exs`,
  `test/mc_emcomm_web/route_policy_test.exs`, and
  `test/mc_emcomm_web/template_contract_test.exs` hold the rules about foreign
  keys, MCP tools, routes, and templates.

Prefer adding a check to adding a rule to AGENTS.md. Text there is loaded into
every agent session, so it is for decisions that no check can express.

## Testing

- Run all tests: `mix test`
- Run one file: `mix test test/mc_emcomm_web/controllers/webhook_controller_test.exs`
- Run one test: `mix test test/mc_emcomm_web/controllers/webhook_controller_test.exs:42`
- Re-run only failures: `mix test --failed`
- Coverage report: `mix test --cover` (CI enforces the threshold set in `mix.exs`)
- A race between two requests needs two real connections, which the sandbox does
  not give a test: use `McEmcomm.RaceCase` (`test/support/race_case.ex`). Its
  tests commit and then empty the tables, so they are never `async`, and two
  suites must not share a database.
- Stack: ExUnit, Ecto SQL Sandbox, Mox, StreamData, `Phoenix.LiveViewTest`,
  PhoenixTest. External HTTP dependencies are stubbed behind behaviours with
  Mox mocks (defined in `test/support/mocks.ex`). MCP requests are built with
  `McEmcommWeb.MCPHelpers` (`test/support/mcp_helpers.ex`) and OAuth fixtures
  with `McEmcomm.OAuthFixtures` (`test/support/fixtures/oauth_fixtures.ex`).

## Database & migrations

- A deploy migrates the database before it restarts the app, so the old
  release runs against the new schema until the restart. Every change is
  therefore expand-contract: ship an additive migration, roll out code, then
  ship a contracting migration in a later deploy. `mix credo` refuses migrations
  that would break the old release or lock a busy table;
  `mix credo explain MC0004` lists the accepted forms.
- Set `lock_timeout` / `statement_timeout` for potentially slow DDL.
- The Ecto `migration_lock` default (`:table_lock`) is kept; `:pg_advisory_lock`
  is an opt-in for teams that need it (`config :mc_emcomm, McEmcomm.Repo, migration_lock: :pg_advisory_lock`).
- Migrations run in prod via `McEmcomm.Release.migrate/0` (`bin/migrate`,
  which `deploy/do/deploy.sh` runs before restarting the app), never
  `mix ecto.migrate` on a prod box.

## Inbound webhooks

- Resend `email.received` events are metadata-only; full content, when needed,
  can be fetched from the Receiving API using the event's email id.
- Signatures are verified manually with the Svix scheme: HMAC-SHA256 over
  `id.timestamp.body`, `whsec_`-stripped base64-decoded key, constant-time
  comparison, ±300s timestamp tolerance. The absence of a `svix` dependency is
  a deliberate decision — do not add one.
- Events are deduplicated on `svix-id` via the `webhook_events` table; handlers
  return 200 fast. Only the `svix-id` (and event type) is persisted — email
  metadata is never stored in the database.
- After dedupe, events are dispatched asynchronously to
  `McEmcomm.Inbound.handle_event/1`, currently a no-op extension point for
  future processing.
- Endpoint: `POST /webhooks/resend`. Point the Resend webhook at
  `https://<host>/webhooks/resend` and set `RESEND_WEBHOOK_SECRET`.

## MCP connector

The app exposes its member portal to Claude as a Model Context Protocol
server at `/mcp` (SPEC.md §28 is the specification; this section is the
how-to). It speaks MCP revision 2026-07-28 only — stateless, no `initialize`,
no sessions, no SSE — and is protected by the app's own OAuth 2.1
authorization server. It is always on, in every environment; there is no
switch to turn it off.

### Local testing with the MCP Inspector

The [MCP Inspector](https://modelcontextprotocol.io/docs/tools/inspector)
needs Node 22.19.0 or newer and runs through `npx`. Its default *protocol
era* is `legacy` (a plain `initialize`), which this server refuses with
`-32022`, so give it a catalog entry pinned to the modern era. Save this as
`mcp-catalog.json` anywhere outside the repo:

    {
      "mcpServers": {
        "mc-emcomm": {
          "type": "http",
          "url": "http://localhost:4000/mcp",
          "protocolEra": "modern"
        }
      }
    }

With `mix phx.server` running, open the web client:

    npx @modelcontextprotocol/inspector --catalog mcp-catalog.json --server mc-emcomm

The Inspector discovers `/.well-known/oauth-protected-resource`, registers
itself (`POST /oauth/register`, a loopback redirect), and sends the browser to
`/oauth/authorize`; log in as a seeded member (the seed output prints the
admin login) and approve. It then holds an audience-bound token and can call
`server/discover`, `tools/list`, and any tool. The useful smoke test is
`start_net` → `add_checkin` → `list_net_checkins` → `end_net`.

The CLI client shares the same catalog and OAuth state file. Run it once
interactively (it prints the authorization URL to open in a browser), then
`--stored-auth-only` reuses the token for scripting and CI:

    npx @modelcontextprotocol/inspector --cli --catalog mcp-catalog.json --server mc-emcomm \
      --method tools/list --format json
    npx @modelcontextprotocol/inspector --cli --catalog mcp-catalog.json --server mc-emcomm \
      --stored-auth-only --method tools/call --tool-name list_active_nets --format json
    npx @modelcontextprotocol/inspector --cli --catalog mcp-catalog.json --server mc-emcomm \
      --stored-auth-only --method tools/call --tool-name add_checkin \
      --tool-args-json '{"net_id":1,"call_sign":"W2ABC","idempotency_key":"k1"}'

`--method tools/list --strict` reports schema-portability problems; the
tool schemas are kept free of the `type: [..., "null"]` array form it flags
(nullable fields use `anyOf`, see `McEmcomm.MCP.Schemas.nullable/2`).

Without the Inspector, mint a token from `iex -S mix` and use `curl`; every
request needs `MCP-Protocol-Version: 2026-07-28`, `Mcp-Method`, `Mcp-Name`
(on `tools/call`), and the `_meta` block:

    user = McEmcomm.Accounts.get_user_by_email("admin@monroecountyemcomm.org")
    scopes = McEmcomm.OAuth.Scopes.permitted_for(McEmcomm.Accounts.Scope.for_user(user))
    {:ok, t} = McEmcomm.OAuth.Tokens.issue(user, "cli", scopes, McEmcomm.OAuth.resource_url())
    t.access_token

    curl -s http://localhost:4000/mcp \
      -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
      -H "MCP-Protocol-Version: 2026-07-28" -H "Mcp-Method: server/discover" \
      -d '{"jsonrpc":"2.0","id":1,"method":"server/discover","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{}}}}'

### Registering the connector in Claude

Claude.ai, Claude Desktop, and Claude mobile share one connector list:
**Settings → Connectors → Add custom connector**, enter the production
endpoint (`https://<host>/mcp`, exactly `MC_EMCOMM_MCP_RESOURCE_URL`), and
**Connect**. Claude reads the two `.well-known` documents, registers a client
dynamically, and opens the site's login and consent screen; the scopes
granted are the ones the account's tier permits (approved members get
`emcomm:member` and `emcomm:operations`; administrators also get
`emcomm:membership`). **Advanced settings** in the same dialog accept a
pre-registered OAuth client id and secret instead of dynamic registration;
set those from `MC_EMCOMM_MCP_STATIC_CLIENT_ID` / `_SECRET`. Claude Code:

    claude mcp add --transport http mc-emcomm https://<host>/mcp

then `/mcp` inside Claude Code to authenticate; it uses a loopback redirect,
which the authorization server accepts on any port.

### Behaviour worth knowing

- Access tokens live 15 minutes and refresh tokens 30 days
  (`MC_EMCOMM_MCP_ACCESS_TOKEN_TTL`, `_REFRESH_TOKEN_TTL`); refresh tokens
  rotate on every use, and reusing a rotated one revokes the whole family.
  Authorization codes live 60 seconds (`_AUTH_CODE_TTL`) and are single-use.
- Every connector route is rate limited per client IP and `/mcp` additionally
  per token (`MC_EMCOMM_MCP_RATE_LIMIT`, per minute); 429 carries `Retry-After`.
- Tools mirror the web UI: any approved member runs nets and reads
  operations, equipment, and catalogs; writes to operations, membership, and
  catalogs need an administrator. Denials are ordinary tool results with
  `isError: true` so the model can explain them; a token missing a scope the
  account could hold is a 403 `insufficient_scope` step-up instead.
- Telemetry: `[:mc_emcomm, :mcp, :request | :tool | :oauth]` events, Prometheus
  metrics from `McEmcomm.PromEx.MCPPlugin` on the private metrics port, and an
  OpenTelemetry span per request. Tokens never appear in logs.

## Observability & health

- `GET /healthz/live` — liveness, always 200, dependency-free.
- `GET /healthz/ready` — readiness from a periodic `SELECT 1` probe cached in
  `:persistent_term`.
- `GET /healthz/version` — `{"version": "<git sha>"}` of the deployed build,
  from the `GIT_SHA` environment variable, which `deploy/do/deploy.sh` records
  in the stage `app.env` (`unknown` when unset, e.g. locally). The
  same value is the OpenTelemetry `service.version` resource attribute.
- Prometheus metrics are served on the port in `METRICS_PORT` (default 9091,
  prod only; dev is fixed at 9091 and test uses an ephemeral port). Nothing scrapes
  them on stage today. The listener binds every interface; it stays private
  because the droplet's cloud firewall admits inbound SSH only, so never open
  that port in the firewall.
- OpenTelemetry is wired for Phoenix (incl. LiveView), Bandit, and Ecto;
  `trace_id`/`span_id` appear in the JSON logs. Tracing exports over OTLP when
  `OTEL_EXPORTER_OTLP_ENDPOINT` is set.
- LiveDashboard: `/dev/dashboard` (administrators only). Mailbox preview (dev): `/dev/mailbox`.

## Deployment

Standing up and operating a stage instance is documented in DEPLOY.md
(the DigitalOcean stage deployment and the runbook for
promoting the first administrator, resetting two-factor authentication, and
rotating the database credential). What a contributor needs to know:

- Deploys are manual (DEPLOY.md). Stage is one droplet: a deploy builds the
  new release, runs its migrations via `McEmcomm.Release.migrate/0` while the
  old release is still serving, then restarts the app in place. The old code
  meets the new schema in that window, which is why "Database & migrations"
  above requires expand-contract.
- Runtime configuration is read from environment variables in
  `config/runtime.exs`. Secrets (set in the stage environment, see DEPLOY.md): `SECRET_KEY_BASE`,
  `DATABASE_URL` (with `DATABASE_CA_CERT_FILE` for DigitalOcean managed
  PostgreSQL, or `DATABASE_SSL=true` to verify against the OS trust store
  instead), `AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY` (a Spaces key;
  also `AWS_REGION`, `AWS_ENDPOINT_URL_S3`, `BUCKET_NAME`), `RESEND_API_KEY`, `RESEND_WEBHOOK_SECRET`, `MAIL_FROM`
  (sender for account emails; must be on a domain verified in Resend), and
  optionally `OTEL_EXPORTER_OTLP_ENDPOINT` / `OTEL_EXPORTER_OTLP_HEADERS`.
  `PHX_HOST` and `MC_EMCOMM_QR_BASE_URL` name the public origin; anything
  that builds an absolute URL must derive from them rather than from the
  request (emails, canonical links and the sitemap use `PHX_HOST`; QR codes and
  sighting links use `MC_EMCOMM_QR_BASE_URL`). Also read in prod: `PORT`,
  `PHX_SERVER`, `POOL_SIZE` (default 10), `ECTO_IPV6`, and
  `DNS_CLUSTER_QUERY` (unset: the release runs as one unclustered node). The
  application-specific variables are tabulated under "Configuration" below.
- The application must keep running continuously: nothing may stop the
  background GenServers (health probe, PromEx, schedulers).
- No CI workflow deploys. Stage deploys are manual only, with the
  `deploy-stage` skill (`.claude/skills/deploy-stage/SKILL.md`).
- Operator commands live in `McEmcomm.Release` and run from the release with
  `/opt/mc-emcomm/_build/prod/rel/mc_emcomm/bin/mc_emcomm eval '...'` on the
  droplet; add new ones there. `eval` starts no Repo, so each function must
  wrap its database work in `Ecto.Migrator.with_repo/2`, as the existing ones
  do; ad-hoc database expressions need `rpc` against the running node instead.

## Configuration

Application-specific environment variables, read in `config/runtime.exs`
unless noted. The standard template variables (`DATABASE_URL`, `SECRET_KEY_BASE`,
`PHX_HOST`, `RESEND_API_KEY`, `RESEND_WEBHOOK_SECRET`, `MAIL_FROM`, …) are
unchanged from the template; see the same file.

| Variable | Purpose | Default |
|---|---|---|
| `MC_EMCOMM_QR_BASE_URL` | Canonical public origin encoded into sighting QR codes | `http://localhost:4000` |
| `MC_EMCOMM_SIGHTING_RAW_RETENTION_DAYS` | Days of raw sighting telemetry kept before the retention task scrubs it | `90` |
| `MC_EMCOMM_NOMINATIM_USER_AGENT` | Identifying UA if geocoding is ever enabled (unused today — map-click is primary) | dev placeholder |
| `MC_EMCOMM_MAP_TILE_URL` | Leaflet OSM tile URL template | `https://tile.openstreetmap.org/{z}/{x}/{y}.png` |
| `MC_EMCOMM_APRS_SERVER` | APRS-IS server the net logger listens to for keyword check-ins | `rotate.aprs2.net` |
| `MC_EMCOMM_APRS_PORT` | APRS-IS filter port | `14580` |
| `MC_EMCOMM_APRS_CALLSIGN` | Call sign the client logs in as (receive-only; never becomes a check-in) | `WB2EOC` |
| `MC_EMCOMM_APRS_PASSCODE` | APRS-IS passcode; `-1` is receive-only | `-1` |
| `MC_EMCOMM_APRS_RADIUS_KM` | Radius around every net location the APRS-IS filter covers | `25` |
| `MC_EMCOMM_MCP_RESOURCE_URL` | Canonical `/mcp` URL: RFC 8707 resource and token audience; must equal the URL users enter in Claude | `https://PHX_HOST/mcp` in prod, `http://localhost:4000/mcp` otherwise |
| `MC_EMCOMM_OAUTH_ISSUER` | OAuth authorization server issuer (the app's origin) | `https://PHX_HOST` in prod, `http://localhost:4000` otherwise |
| `MC_EMCOMM_MCP_ACCESS_TOKEN_TTL` | Access token lifetime, seconds | `900` |
| `MC_EMCOMM_MCP_REFRESH_TOKEN_TTL` | Refresh token lifetime, seconds | `2592000` |
| `MC_EMCOMM_MCP_AUTH_CODE_TTL` | Authorization code lifetime, seconds | `60` |
| `MC_EMCOMM_MCP_RATE_LIMIT` | Requests per minute per IP on every connector route (`/mcp` included), and per token on `/mcp` | `120` |
| `MC_EMCOMM_MCP_STATIC_CLIENT_ID`, `MC_EMCOMM_MCP_STATIC_CLIENT_SECRET` | Optional pre-registered OAuth client for Claude's Advanced settings | unset |
| `BUCKET_NAME`, `AWS_*` | S3-compatible bucket + credentials (`ReqS3`). `BUCKET_NAME` is read in `config/runtime.exs` (required in prod) and defaults to `mc-emcomm-dev` in `config/dev.exs`; `AWS_*` is read by `req_s3` itself | `BUCKET_NAME`: `mc-emcomm-dev` (dev only) |
| `METRICS_PORT` | Prometheus listener port, prod only (`config/runtime.exs`) | `9091` |
| `PGPORT` | Local/CI Postgres port, read in `config/dev.exs` and `config/test.exs` only | `5432` |

## Privacy & retention

- Member PII (call signs, addresses, QTH points) never renders on public
  routes. Sighting IP/user-agent/client-hint/geolocation columns are
  admin-only, gated at the query layer as well as the template. Outside the
  admin sighting log, a sighting shows its submitter's email and call sign only
  while that member is approved.
- A supervised `McEmcomm.RetentionScrubber` GenServer (no Oban — see the
  spec's non-goals) periodically nulls raw sighting telemetry older than
  `MC_EMCOMM_SIGHTING_RAW_RETENTION_DAYS`.

## Add-ons (documented, not installed)

- **Assent** (`~> 0.3`) — OAuth/OIDC *login* with third-party providers. Add a
  `user_identities` table keyed on `user_id + provider + uid` with a unique
  index on `{provider, uid}`; configure providers from environment variables.
  (Unrelated to the app's own OAuth 2.1 *server* for the MCP connector, which
  is hand-rolled by design.)
- **Cachex** (`4.1.x`) — add when a real caching need appears.
- `logger_json` is installed and uses its `Basic` formatter; its other
  formatters (`GoogleCloud`, `Datadog`, `Elastic`) are a config change if a
  log sink ever needs one.
- Community agent skills/plugins (`claude-code-elixir`, `claude-elixir-phoenix`,
  `bmad-elixir`, HexDocs MCP, ElixirLS MCP) are references only; skills are
  executable instructions — review before adopting.
