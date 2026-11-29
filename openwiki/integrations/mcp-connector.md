---
type: integration
title: MCP Connector and Tool Catalog
description: How the hand-rolled, stateless MCP 2026-07-28 server at POST /mcp works - plug pipeline, protocol/header rules, JSON-RPC error codes, the Registry tools/call pipeline, schema subset, OAuth scopes, rate limiting, telemetry, and how to add or change a tool.
tags: [mcp, json-rpc, oauth-scopes, tools, rate-limiting, telemetry, elixir, phoenix]
verified:
  - by: openwiki/0.9.0
    at: 2026-11-29T19:27:26.390Z
sources:
  - id: openwiki-source-623d21656e31ebf3d3869697
    resource: repo://config/runtime.exs
  - id: openwiki-source-35e7648cdfb7262dbe3eb892
    resource: repo://lib/mc_emcomm_web/endpoint.ex
  - id: openwiki-source-d5832dded96571e1255f5dbd
    resource: repo://lib/mc_emcomm_web/mcp/transport.ex
  - id: openwiki-source-969c5bb5892214aa1f98a20e
    resource: repo://lib/mc_emcomm_web/plugs/mcp_auth.ex
  - id: openwiki-source-3e6e68251b33874df58204c7
    resource: repo://lib/mc_emcomm_web/plugs/mcp_body_parser.ex
  - id: openwiki-source-663834157f8fbf6911cd9928
    resource: repo://lib/mc_emcomm_web/plugs/mcp_enabled.ex
  - id: openwiki-source-67afb5ab36621375b4149af7
    resource: repo://lib/mc_emcomm_web/plugs/mcp_rate_limit.ex
  - id: openwiki-source-c440261b7012131fce595b92
    resource: repo://lib/mc_emcomm_web/router.ex
  - id: openwiki-source-16f720c528343fec3fff41f0
    resource: repo://lib/mc_emcomm/mcp/context.ex
  - id: openwiki-source-5a0b89229d356d4ad9d06e0e
    resource: repo://lib/mc_emcomm/mcp/cursor.ex
  - id: openwiki-source-23b8e75d42a6b8238a467a3a
    resource: repo://lib/mc_emcomm/mcp/protocol.ex
  - id: openwiki-source-3986d97a8a45bbb79e7791dd
    resource: repo://lib/mc_emcomm/mcp/rate_limiter.ex
  - id: openwiki-source-01012681a0a86179fa6e78e0
    resource: repo://lib/mc_emcomm/mcp/schema.ex
  - id: openwiki-source-ed0dcab007a2a1161210d5b8
    resource: repo://lib/mc_emcomm/mcp/tool.ex
  - id: openwiki-source-cfe7f6d06dfc9af5a0f266e5
    resource: repo://lib/mc_emcomm/mcp/tools/end_net.ex
  - id: openwiki-source-f0afe76aa9dbdb89f1e3f95f
    resource: repo://lib/mc_emcomm/mcp/tools/registry.ex
  - id: openwiki-source-fa3677594b4fbee792f17d0b
    resource: repo://lib/mc_emcomm/mcp/tools/support.ex
  - id: openwiki-source-c054b92f71c0cd9ce3583dfb
    resource: repo://lib/mc_emcomm/oauth.ex
  - id: openwiki-source-f51569143a29794cae9000c6
    resource: repo://lib/mc_emcomm/oauth/scopes.ex
  - id: openwiki-source-aa92ae410e8bc103d61ca785
    resource: repo://lib/mc_emcomm/prom_ex/mcp_plugin.ex
  - id: openwiki-source-4bfe8defae8b996894b5322f
    resource: repo://test/mc_emcomm/mcp/tools_test.exs
generated: { by: "openwiki/0.9.0", at: "2026-11-29T19:27:26.390Z" }
---

# MCP Connector and Tool Catalog

The app exposes a Model Context Protocol (MCP) server at `/mcp` so an AI client can act on the Monroe County ARES/RACES portal *as the signed-in member*. It implements **only** MCP revision `2026-07-28` and is written by hand: there is no MCP framework dependency, and the JSON Schema validator, rate limiter, OAuth server and cursor codec are all in-repo.

Authorization (who gets a token, consent, PKCE, dynamic client registration) lives in [OAuth Authorization Server](./oauth-authorization-server.md). The tier model that decides what a user may do is in [Permissions and Tiers](../concepts/permissions-and-tiers.md). A step-by-step recipe for a new tool is in [Adding an MCP Tool](../workflows/adding-an-mcp-tool.md); metrics are covered in [Observability and Health](../operations/observability-and-health.md).

## Design rules

- **Stateless.** Every request is one HTTP POST carrying exactly one JSON-RPC message, fully described by its bearer token, headers and body. There is no `initialize` handshake, no session id, no `ping`, and no SSE; every response is a single JSON document (`McEmcomm.MCP.Protocol`, `McEmcommWeb.MCP.Transport`).
- **Only three methods:** `server/discover`, `tools/list`, `tools/call`. Anything else is `-32601` with HTTP 404. Notifications are accepted and discarded with HTTP 202. `GET` and `DELETE /mcp` (the old stream and session teardown) answer 405; `OPTIONS` is a CORS preflight.
- **Tools are thin adapters.** A tool calls the *existing* contexts (`Net`, `Members`, `Operations`, ...) as the authenticated user and never duplicates business logic or authorization. It must still re-check the live `Scope`, because a token's scopes are a ceiling, not a grant (see [Scopes](#scopes-and-role-checks)).
- **Never log tokens.** Raw bearer values are hashed for lookup and never logged; the 401 challenge never reveals whether a token existed; telemetry carries `user_id`, never token data.
- **No framework deps.** The one approved dependency if full Draft 2020-12 validation is ever needed is `jsv`; `ex_json_schema` is explicitly ruled out (note in `McEmcomm.MCP.Schema`).
- **Opt-in.** Every MCP and OAuth route returns 404 unless `MC_EMCOMM_MCP_ENABLED` is on (default on in dev/test, off in prod).

## Request flow

`POST /mcp` passes through the router's `:mcp_api` and `:mcp_auth` pipelines, the endpoint-level body parser, then the transport, which hands `tools/call` to the Registry.

```mermaid
sequenceDiagram
    participant C as MCP client
    participant E as Endpoint and MCPBodyParser
    participant P as Plugs
    participant T as Transport
    participant PR as Protocol
    participant R as Registry
    participant L as Tool module
    participant X as Context module

    C->>E: POST /mcp with bearer token and JSON-RPC body
    E->>E: decode JSON into assigns.mcp_message
    E->>P: MCPEnabled then MCPCors then MCPRateLimit by IP
    P->>P: MCPAuth verifies token and audience
    P->>P: MCPRateLimit by token id
    P->>T: conn with mcp_context
    T->>T: check Origin header
    T->>PR: decode envelope and validate_headers
    PR-->>T: request or JSON-RPC error
    T->>R: call name, arguments, context
    R->>R: fetch tool and check token scope
    R->>R: check live role and validate input schema
    R->>L: run args, context
    L->>X: existing context function as the user
    X-->>L: result or error
    L-->>R: structured map
    R->>R: validate output schema
    R-->>T: CallToolResult
    T-->>C: 200 JSON-RPC response with serverInfo in meta
```

Caption: end-to-end handling of a `tools/call`; protocol failures short-circuit at the Plugs or Protocol steps, tool failures return as normal results.

### Pipeline details

1. **Router** (`lib/mc_emcomm_web/router.ex`). `:mcp_api` = `MCPEnabled` (404 when disabled), `MCPCors`, and `MCPRateLimit key: :ip`. `POST /mcp` additionally goes through `:mcp_auth` = `MCPAuth` then `MCPRateLimit key: :token`. `GET`/`DELETE`/`OPTIONS /mcp` skip auth and reach the transport directly for their 405/204 answers.
2. **Body parsing.** `McEmcommWeb.Plugs.MCPBodyParser` is a `Plug.Parsers` parser placed ahead of `:json` for `application/json` on `/mcp` only. It decodes the body itself so malformed JSON becomes a JSON-RPC `-32700` error rather than the app's generic 400, and stores the result in `conn.assigns.mcp_message`. Body size limits still come from `Plug.Parsers` (oversized body = 413).
3. **Authentication** (`McEmcommWeb.Plugs.MCPAuth`). Parses `Authorization: Bearer`, calls `Tokens.verify_access/2` with audience `OAuth.resource_url()` (`MC_EMCOMM_MCP_RESOURCE_URL`, exact match), and assigns a fresh `McEmcomm.MCP.Context` (`scope` from `Scope.for_user/1`, `scopes` the token carries, `client_id`, `token_id`). Failures are 401 with a `WWW-Authenticate: Bearer ... resource_metadata="..."` header pointing at the RFC 9728 protected-resource metadata, which is how a client discovers the authorization server. The `Context` is rebuilt per request; nothing persists.
4. **Transport** (`McEmcommWeb.MCP.Transport`). Checks `Origin` when present (DNS-rebinding defense, via `OAuth.allowed_origin?/1`, otherwise 403), reads the parsed message, classifies it with `Protocol.decode/1`, validates headers, mirrors `Mcp-Method`/`Mcp-Name` on the response, and dispatches.
5. **Registry** runs the tool pipeline (below) and the transport wraps the result with `Protocol.result/1`.

## Protocol rules and error codes

`McEmcomm.MCP.Protocol` owns the wire rules.

**Envelope.** Exactly one JSON-RPC 2.0 message. Batches, client-sent responses, non-objects `params`, and ids that are not a string or integer (including null) are `-32600`. A message with no `id` is a notification.

**Required headers and `_meta`** for every request:

| Check | Failure |
| --- | --- |
| `MCP-Protocol-Version` header must equal `2026-07-28` (a missing header counts as an unsupported legacy version) | `-32022` with `data.supported`, `supportedVersions`, `requested` |
| `params._meta["io.modelcontextprotocol/protocolVersion"]` must be present | `-32602` |
| ...and equal the header | `-32020` |
| `Mcp-Method` header must be present and equal the body `method` | `-32020` |
| `Mcp-Name` header must equal `params.name` on `tools/call` (supports the `=?base64?...?=` sentinel encoding) | `-32020` |

**Error codes and HTTP status.**

| Code | Meaning | HTTP |
| --- | --- | --- |
| `-32700` | Parse error (body is not JSON) | 400 |
| `-32600` | Invalid request (batch, bad id, not JSON-RPC, forbidden Origin, non-JSON content type) | 400 (403 for Origin) |
| `-32601` | Method not found | 404 |
| `-32602` | Invalid params (missing `_meta` version, unknown cursor, unknown tool) | 400 |
| `-32603` | Internal error | 500 |
| `-32020` | Header mismatch | 400 |
| `-32022` | Unsupported protocol version | 400 |

`Protocol.http_status/1` maps `-32601` to 404, `-32603` to 500 and everything else to 400.

**Results.** Every result gets `resultType: "complete"` and `_meta["io.modelcontextprotocol/serverInfo"]` (name `mc_emcomm`, version from the configured git SHA). `server/discover` returns `supportedVersions`, `capabilities: {tools: {}}`, human `instructions`, and a one-hour public cache hint. Client name/version (`_meta` clientInfo, truncated to 120 characters) are for logging and tracing only and are never a security input.

**Two failure channels.** Protocol problems are JSON-RPC errors (or an HTTP 401/403/429 from the plugs). Anything the model can act on (wrong role, invalid arguments, business-rule refusal) is a normal `CallToolResult` with `isError: true` and an actionable sentence.

## Tool pipeline in the Registry

`McEmcomm.MCP.Tools.Registry` holds the ordered `@tools` list and implements `tools/list` and `tools/call`.

- **Order is part of the contract.** `tools/list` returns tools in `@tools` order, paginated 50 per page with opaque base64 offset cursors (`McEmcomm.MCP.Cursor`; a bad cursor is `-32602`). The result carries `ttlMs: 300000` and `cacheScope: "public"`. Order is kept stable because clients and LLM prompt caches key on it.
- **`call/3` steps**, in order:
  1. `fetch_tool` - unknown name returns `{:error, :unknown_tool}` (protocol error `-32602`).
  2. `check_scope` - see below; may return `{:error, {:insufficient_scope, scope}}`, which the transport turns into HTTP 403.
  3. Inside a `:telemetry.span([:mc_emcomm, :mcp, :tool], ...)`: `check_role` (live role; `:admin` needs `Scope.admin?`, `:member` needs an approved member or admin), then `check_arguments` against `input_schema` (message `Invalid arguments: ...`), then `module.run/2`.
  4. A `{:ok, map}` is validated against `output_schema`; success yields `content` (JSON text), `structuredContent`, `isError: false`. A schema violation, or an exception raised in `run/2`, is logged and turned into a generic `isError: true` result that tells the user to contact an administrator; exceptions never leak.
  5. `{:error, reason}` goes through `Tools.Support.format_error/1` (strings pass through, changesets become `Validation failed: field message.`, known atoms such as `:illegal_transition` get friendly text).
- **Catalog.** About three dozen tools grouped by area: net logger (`list_active_nets`, `start_net`, `add_checkin`, `end_net`, `list_net_checkins`); operations (list/get/create/update/delete, locations, RSVPs, attendance); membership (pending list, invite, approve, transition, get); profile and directory (`get_my_profile`, `update_my_profile`, `search_members`); and equipment/catalogs/locations/documents. Reads and writes are always separate tools.

### Scopes and role checks

Three scopes exist (`McEmcomm.OAuth.Scopes`): `emcomm:member`, `emcomm:operations`, `emcomm:membership`. Approved members may hold member and operations; admins additionally hold membership; pending, rejected, inactive or profile-less users hold none. Tokens never carry a scope the live role doesn't permit (intersection at issuance and refresh), and each call re-checks the live role on top.

The Registry's scope check distinguishes two cases:

- The token **lacks a scope the role could hold** - a *step-up*: HTTP 403 with `WWW-Authenticate: Bearer error="insufficient_scope", scope="..."`, so the client can re-authorize.
- The role can **never** hold the scope - the check passes and the role check yields an `isError` tool result, so the client doesn't loop through re-authorization it cannot satisfy.

## Tool contract

Each tool module `use McEmcomm.MCP.Tool` and implements the `McEmcomm.MCP.Tool` behaviour: `name/0`, `title/0`, `description/0`, `input_schema/0`, `output_schema/0`, `annotations/0`, `required_scope/0`, `required_role/0` (`:member` or `:admin`), and `run(args, context)`. The macro imports `McEmcomm.MCP.Tools.Support` and aliases `Context` and `Schemas`.

- Names are `snake_case`, at most 30 characters, unique.
- `annotations/0` uses `Tool.read_only/0` or `Tool.write/1` (`destructive:`, `idempotent:`); `Tool.definition/1` adds the `title` annotation for `tools/list`.
- Schemas are built with the helpers in `McEmcomm.MCP.Schemas` (`object/2`, `id/1`, `string/2`, `nullable/2`, `page/2`, `no_arguments/0`, shared shapes such as `net/0`, `operation/0`, `member/0`). Output shapes are shared with `McEmcomm.MCP.Tools.Present`, which projects structs into maps.
- `Tools.Support` gives `approved_member/1` (an admin with no approved member profile gets an actionable error for net logging, attendance and profile tools), `fetch/3` (uniform "not found" or "id must be an integer"), `page/4` (cursor pagination as `{key => items, "next_cursor"}`), date/datetime/point parsers, and `format_error/1`.
- Idempotence is designed in where retries are likely: `end_net` on an ended net is a no-op, and `add_checkin` honours an `idempotency_key`.

### Supported schema subset

`McEmcomm.MCP.Schema` is a hand-rolled validator for the JSON Schema 2020-12 subset the tools use: `type` (single or list), `anyOf`, `enum`, `const`, `required`, `properties`, `additionalProperties: false`, `items`, `minimum`, `maximum`, `minLength`, `maxLength`, `minItems`, `maxItems`. Keywords such as `description`, `format`, `default`, `title` are ignored, so a `format: date-time` is documentation only and the tool must parse the value (e.g. `Support.parse_datetime/2`). Integer type accepts whole floats. `anyOf` reports a combined "must be X or Y" message (the nullable pattern). Using any keyword outside this list will silently not be enforced.

## Rate limiting

`McEmcomm.MCP.RateLimiter` is a fixed-window counter on a public named `:ets` table, one counter per `{key, current_minute}`, started in the application supervision tree. `check/3` returns `:ok` while the count is at most the limit, else `{:error, retry_after_seconds}`. A GenServer sweeps past-window counters each minute.

`McEmcommWeb.Plugs.MCPRateLimit` applies it twice on `/mcp`: first per client IP before authentication (uses `Fly-Client-IP` if present, else `conn.remote_ip`), then per token id after authentication so one credential can't spend another's budget. Over limit returns HTTP 429 `rate_limited` with `Retry-After`. The OAuth endpoints use the IP key. The limit is `MC_EMCOMM_MCP_RATE_LIMIT` requests per minute (default 120; effectively unlimited in test). Counters are node-local, so with several machines the ceiling scales with machine count - an abuse brake, not a quota.

## Telemetry and tracing

- **Request event** `[:mc_emcomm, :mcp, :request, :stop]`: emitted once per request from the transport with `duration`, `count`, and metadata `method`, `tool`, `outcome` (`:ok`, `:error`, `:tool_error`, `:insufficient_scope`, `:method_not_found`, `:accepted`) and `user_id`.
- **Tool span** `[:mc_emcomm, :mcp, :tool]` from the Registry, with `tool`, `user_id`, and `outcome` (`:ok` or `:error`).
- **OAuth event** `[:mc_emcomm, :mcp, :oauth]` (from the OAuth controller and consent screen).
- `McEmcomm.PromEx.MCPPlugin` turns these into Prometheus counters and millisecond histograms (by method/outcome and by tool/outcome), exposed on the private metrics port; `McEmcommWeb.Telemetry` defines the matching summaries.
- **OpenTelemetry.** The transport wraps `server/discover`, `tools/list` and `tools/call` in an `mcp.<method>` span, parented on the W3C `traceparent`/`tracestate`/`baggage` carried in `_meta`, with attributes `mcp.method.name`, `mcp.protocol.version`, `mcp.client.name`, `mcp.client.version`, `enduser.id`, and `mcp.tool.name`.

## Configuration

Set under `config :mc_emcomm, :mcp` in `config/runtime.exs` (test config is authoritative in tests):

| Variable | Purpose | Default |
| --- | --- | --- |
| `MC_EMCOMM_MCP_ENABLED` | Turns the connector and OAuth routes on | on in dev/test, off in prod |
| `MC_EMCOMM_MCP_RESOURCE_URL` | Canonical `/mcp` URL and required token audience | public origin + `/mcp` |
| `MC_EMCOMM_OAUTH_ISSUER` | Authorization server issuer | public origin |
| `MC_EMCOMM_MCP_RATE_LIMIT` | Requests per minute per token/IP | 120 |
| `MC_EMCOMM_MCP_ACCESS_TOKEN_TTL` / `..._REFRESH_TOKEN_TTL` / `..._AUTH_CODE_TTL` | Token lifetimes in seconds | 900 / 2592000 / 60 |

## Adding or changing a tool

See [Adding an MCP Tool](../workflows/adding-an-mcp-tool.md) for the full recipe. In short:

1. Create a module under `lib/mc_emcomm/mcp/tools/` that `use McEmcomm.MCP.Tool`, with schemas from `Schemas` and a `run/2` that calls an existing context function. Add a new context function first if one is missing; do not put business rules in the tool.
2. Choose `required_scope/0` from `Scopes` and `required_role/0` (`:admin` for admin-only writes). Return `{:error, string | changeset | atom}` for refusals and add a `format_error/1` clause for a new atom.
3. Append the module to `@tools` in `Registry`. Appending (rather than inserting) keeps existing list order stable for cached clients; document the area in the comment groups there.
4. Keep `output_schema/0` honest: a result that fails it is converted to an error for the user.
5. Extend `test/mc_emcomm/mcp/tools_test.exs`.

Changing an existing tool's schema changes what clients cached from `tools/list`; prefer additive, optional arguments.

## Tests

`test/mc_emcomm/mcp/tools_test.exs` drives tools through `Registry.call/3` with contexts built from real fixture users, exactly as the transport does, so scope, live role, argument validation and output-schema conformance are all exercised. Notable cases:

- Net lifecycle (`start_net` -> `add_checkin` -> `list_net_checkins` -> `end_net`), location name resolution, `idempotency_key`, and unknown ids reported as tool errors, not crashes.
- Cursor pagination across 55 assets (50 + 5).
- Role splits: members read and admins write; admins without a member profile can read nets but not start them; pending members cannot search the directory.
- **Scope enforcement:** a token with only `emcomm:member` calling `list_ops` returns `{:error, {:insufficient_scope, "emcomm:operations"}}`; every tool denies a pending member even holding all scopes; every `:admin` tool denies an approved member; every tool's scope is one the server issues, names are at most 30 characters and unique.

## Failure and invariant summary

- Disabled connector: 404 everywhere. Missing/invalid token: 401 with challenge. Rate limited: 429 plus `Retry-After`. Wrong Origin: 403.
- Legacy or mismatched protocol/headers: `-32022` / `-32020`, never served.
- Missing scope the role could hold: 403 step-up. Wrong role, bad args, business refusal, tool crash, or bad output: HTTP 200 with `isError: true`.
