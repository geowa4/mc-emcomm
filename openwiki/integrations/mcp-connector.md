---
type: integration
title: MCP Connector and Tool Catalog
description: How the hand-rolled, stateless MCP 2026-07-28 server at POST /mcp works - plug pipeline, protocol/header rules, JSON-RPC error codes, the Registry tools/call pipeline, schema subset, OAuth scopes, rate limiting, telemetry, and how to add or change a tool.
tags: [mcp, json-rpc, oauth-scopes, tools, rate-limiting, telemetry, elixir, phoenix]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-31T20:05:15.603Z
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
  - id: openwiki-source-36fa8d2d22d24590721b4754
    resource: repo://lib/mc_emcomm/mcp/schemas.ex
  - id: openwiki-source-ed0dcab007a2a1161210d5b8
    resource: repo://lib/mc_emcomm/mcp/tool.ex
  - id: openwiki-source-b29fe746b14b8341f38f3b62
    resource: repo://lib/mc_emcomm/mcp/tools/add_checkin.ex
  - id: openwiki-source-9e05d0d8cb5f0f24a0170003
    resource: repo://lib/mc_emcomm/mcp/tools/checkin_location.ex
  - id: openwiki-source-f0b6e3b9d356cd0a55af7f7d
    resource: repo://lib/mc_emcomm/mcp/tools/edit_checkin.ex
  - id: openwiki-source-cfe7f6d06dfc9af5a0f266e5
    resource: repo://lib/mc_emcomm/mcp/tools/end_net.ex
  - id: openwiki-source-d633b8aae5bda6a6bd226f73
    resource: repo://lib/mc_emcomm/mcp/tools/get_asset.ex
  - id: openwiki-source-5c6efe41ad0b66b1673f8acd
    resource: repo://lib/mc_emcomm/mcp/tools/get_op_attachment_url.ex
  - id: openwiki-source-f1de90c8c172f14e39eacd45
    resource: repo://lib/mc_emcomm/mcp/tools/list_op_routes.ex
  - id: openwiki-source-2d4871b3fc9ae78c52999792
    resource: repo://lib/mc_emcomm/mcp/tools/nearest_stations.ex
  - id: openwiki-source-ea740fc230b09dc20bbe9500
    resource: repo://lib/mc_emcomm/mcp/tools/positions.ex
  - id: openwiki-source-26b458bc869f82c919ba30be
    resource: repo://lib/mc_emcomm/mcp/tools/present.ex
  - id: openwiki-source-f0afe76aa9dbdb89f1e3f95f
    resource: repo://lib/mc_emcomm/mcp/tools/registry.ex
  - id: openwiki-source-38cb76ab9fa769fca68c9f56
    resource: repo://lib/mc_emcomm/mcp/tools/set_net_tactical_call_sign.ex
  - id: openwiki-source-44112fc7b697524c2a050bd9
    resource: repo://lib/mc_emcomm/mcp/tools/set_op_tactical_call_sign.ex
  - id: openwiki-source-fa3677594b4fbee792f17d0b
    resource: repo://lib/mc_emcomm/mcp/tools/support.ex
  - id: openwiki-source-c7705608fa0209e439d44eab
    resource: repo://lib/mc_emcomm/mcp/tools/update_op_location.ex
  - id: openwiki-source-68120bc981fe8db39036d319
    resource: repo://lib/mc_emcomm/members.ex
  - id: openwiki-source-f876933f57c8d63be4dc43b4
    resource: repo://lib/mc_emcomm/net.ex
  - id: openwiki-source-c054b92f71c0cd9ce3583dfb
    resource: repo://lib/mc_emcomm/oauth.ex
  - id: openwiki-source-f51569143a29794cae9000c6
    resource: repo://lib/mc_emcomm/oauth/scopes.ex
  - id: openwiki-source-aa92ae410e8bc103d61ca785
    resource: repo://lib/mc_emcomm/prom_ex/mcp_plugin.ex
  - id: openwiki-source-c193d40a6466211099cf8338
    resource: repo://SPEC.md
  - id: openwiki-source-771f97fd17492c9073b2c29c
    resource: repo://test/mc_emcomm/mcp/net_checkin_tools_test.exs
  - id: openwiki-source-4ecf696118df9248e2948b50
    resource: repo://test/mc_emcomm/mcp/net_session_tools_test.exs
  - id: openwiki-source-7ec511b76b3b710ccb295e49
    resource: repo://test/mc_emcomm/mcp/position_tools_test.exs
  - id: openwiki-source-8e79a2d91b82b589cc7e7fe1
    resource: repo://test/mc_emcomm/mcp/tool_catalog_test.exs
  - id: openwiki-source-4bfe8defae8b996894b5322f
    resource: repo://test/mc_emcomm/mcp/tools_test.exs
generated: { by: "claude-code", at: "2026-12-31T20:05:15.603Z" }
---

# MCP Connector and Tool Catalog

The app exposes a Model Context Protocol (MCP) server at `/mcp` so an AI client can act on the Monroe County ARES/RACES portal *as the signed-in member*. It implements **only** MCP revision `2026-07-28` and is written by hand: there is no MCP framework dependency, and the JSON Schema validator, rate limiter, OAuth server and cursor codec are all in-repo.

Authorization (who gets a token, consent, PKCE, dynamic client registration) lives in [OAuth Authorization Server](./oauth-authorization-server.md). The tier model that decides what a user may do is in [Permissions and Tiers](../concepts/permissions-and-tiers.md). A step-by-step recipe for a new tool is in [Adding an MCP Tool](../workflows/adding-an-mcp-tool.md); the token and step-up lifecycle is traced in [MCP Authorization Flow](../workflows/mcp-authorization-flow.md); test patterns are in [MCP Testing](../testing/mcp-testing.md); metrics are covered in [Observability and Health](../operations/observability-and-health.md).

## Design rules

- **Stateless.** Every request is one HTTP POST carrying exactly one JSON-RPC message, fully described by its bearer token, headers and body. There is no `initialize` handshake, no session id, no `ping`, and no SSE; every response is a single JSON document (`McEmcomm.MCP.Protocol`, `McEmcommWeb.MCP.Transport`).
- **Only three methods:** `server/discover`, `tools/list`, `tools/call`. Anything else is `-32601` with HTTP 404. Notifications are accepted and discarded with HTTP 202. `GET` and `DELETE /mcp` (the old stream and session teardown) answer 405; `OPTIONS` is a CORS preflight.
- **Tools are thin adapters.** A tool calls the *existing* contexts (`Net`, `Members`, `Operations`, ...) as the authenticated user and never duplicates business logic or authorization. It must still re-check the live `Scope`, because a token's scopes are a ceiling, not a grant (see [Scopes](#scopes-and-role-checks)).
- **Never log tokens.** Raw bearer values are hashed for lookup and never logged; the 401 challenge never reveals whether a token existed; telemetry carries `user_id`, never token data.
- **No framework deps.** The one approved dependency if full Draft 2020-12 validation is ever needed is `jsv`; `ex_json_schema` is explicitly ruled out (note in `McEmcomm.MCP.Schema`).
- **Always on.** The connector and its OAuth routes are served in every environment; there is no setting that turns them off.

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
    E->>P: MCPCors then MCPRateLimit by IP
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

1. **Router** (`lib/mc_emcomm_web/router.ex`). `:mcp_api` = `MCPCors` and `MCPRateLimit key: :ip`. `POST /mcp` additionally goes through `:mcp_auth` = `MCPAuth` then `MCPRateLimit key: :token`. `GET`/`DELETE`/`OPTIONS /mcp` skip auth and reach the transport directly for their 405/204 answers.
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

- **Order is part of the contract.** `tools/list` returns tools in `@tools` order, paginated 50 per page with opaque base64 offset cursors (`McEmcomm.MCP.Cursor`; a bad cursor is `-32602`). There are more than 50 tools, so the list has two pages and a client must follow `nextCursor` to see them all. The result carries `ttlMs: 300000` and `cacheScope: "public"`. Order is kept stable because clients and LLM prompt caches key on it.
- **`call/3` steps**, in order:
  1. `fetch_tool` - unknown name returns `{:error, :unknown_tool}` (protocol error `-32602`).
  2. `check_scope` - see below; may return `{:error, {:insufficient_scope, scope}}`, which the transport turns into HTTP 403.
  3. Inside a `:telemetry.span([:mc_emcomm, :mcp, :tool], ...)`: `check_role` (live role; `:admin` needs `Scope.admin?`, `:member` needs an approved member or admin, `:pending` also admits a member waiting for approval), then `check_arguments` against `input_schema` (message `Invalid arguments: ...`), then `module.run/2`.
  4. A `{:ok, map}` is validated against `output_schema`; success yields `content` (JSON text), `structuredContent`, `isError: false`. A schema violation, or an exception raised in `run/2`, is logged and turned into a generic `isError: true` result that tells the user to contact an administrator; exceptions never leak.
  5. `{:error, reason}` goes through `Tools.Support.format_error/1` (strings pass through, changesets become `Validation failed: field message.`, known atoms such as `:illegal_transition` get friendly text).
- **Catalog.** Sixty-five tools, in `@tools` order, grouped by area with a comment per group in `Registry`:
  - *Net logger* (`emcomm:member`, 15): `list_active_nets`, `list_past_nets`, `start_net`, `add_checkin`, `set_net_tactical_call_sign`, `edit_checkin`, `check_out_station`, `assign_net_control`, `vacate_net_control`, `end_net`, `rename_net`, `set_net_aprs_keyword`, `set_net_operation`, `list_net_checkins`, `nearest_stations`.
  - *Operations* (`emcomm:operations`, 19): list/get/create/copy/update/delete, `add_op_location`/`update_op_location`/`remove_op_location`, `list_op_waypoints`/`import_op_waypoints`, RSVPs, attendance (including `record_op_attendance`), plus `list_op_routes`, `get_op_attachment_url` and `set_op_tactical_call_sign`.
  - *Membership* (`emcomm:membership`, 15): pending list, invite, approve, transition, `correct_member_account`, get, `propose_member_sync`/`accept_member_sync`, plus the leadership position tools `list_positions`, `create_position`, `update_position`, `assign_position`, `vacate_position`, `reorder_positions` and `delete_position`.
  - *Profile and directory* (`emcomm:member`, 5): `get_my_profile`, `update_my_profile`, `propose_my_sync`, `accept_my_sync`, `search_members`. The sync tools are described in [Call-Sign License Lookup](call-sign-lookup.md#license-sync).
  - *Equipment, catalogs, locations, documents* (11): reads need `emcomm:member`, writes `emcomm:membership`.

  Reads and writes are always separate tools.

### Net logger tools

Every net tool works on a net by its id and calls one `Net` function, under the rules of the net page (see [Net Logger](../concepts/net-logger.md)). The writes need an approved member profile, so an administrator without one is refused.

| Tool | Effect | Behaviour |
| --- | --- | --- |
| `list_past_nets` | read | Ended nets, newest first, paged. The ids go to `list_net_checkins`. |
| `edit_checkin` | write | Corrects call sign (the member is matched again), tactical call sign, notes and location, on the air or after the net has ended. Only the fields sent change; null clears notes or the tactical call sign. |
| `check_out_station` | destructive | Ends one open check-in by id and vacates net control when the station is the operator's. One that has already ended is returned unchanged. |
| `assign_net_control`, `vacate_net_control` | destructive | Assigning without `member_id` takes the role for the caller. Only an approved member can hold it, and an ended net refuses both. |
| `rename_net` | write | Also after the net has ended. |
| `set_net_aprs_keyword`, `set_net_operation` | write | Only while the net is on the air. The keyword is one word, unique among nets on the air; the operation must be in progress, and null clears it. |

`add_checkin` and `edit_checkin` take `location` as a name. `Tools.CheckinLocation.ref/2` turns `"qth"`, `"none"`, or the name of a catalog location or of one of the net's operation locations into the reference `Net` resolves; an unknown name is refused with the list of valid ones.

### Operation editing tools

These need the administrator role as well as `emcomm:operations`.

- `copy_op` copies an operation with its locations, attachments and routes through `Operations.copy_operation/3`. `starts_at` and `ends_at` are required; title, description and visibility are the source's unless given.
- `update_op_location` changes a location in place, so its id stays. Only the fields sent change, and a name the operation already uses is refused. Sightings and check-ins already recorded are not re-matched or moved.
- `list_op_waypoints` and `import_op_waypoints` offer a GPX attachment's waypoints and add the ones named; see [GPX routes](../concepts/gpx-routes.md#mcp-waypoints).

Attachments can be neither uploaded nor deleted through the connector. `SPEC.md` §28 lists, under "Pending", what else the website has that the connector does not.

### Leadership position tools

Administrators can list, create, update, reorder, assign, vacate and delete leadership positions. `Members.assign_position/2` applies as on the website: only an approved member can hold a position, and assigning a held one replaces its holder. `assign_position` and `vacate_position` are therefore marked destructive. `delete_position` refuses a position that a member holds.

The connector is deliberately stricter than `/admin/positions` in one respect. A position with `grants_admin` makes its holder an administrator, so making or unmaking one stays in the browser. No tool accepts `grants_admin`, and `Tools.Positions.fetch_for_holder_change/1` refuses to assign or vacate a position that has it, naming `/admin/positions`; `fetch_for_deletion/1` likewise refuses to delete one. Such a position can still be listed, renamed and reordered. `transition_member` is unaffected: leaving `approved` vacates every position.

### Scopes and role checks

Three scopes exist (`McEmcomm.OAuth.Scopes`): `emcomm:member`, `emcomm:operations`, `emcomm:membership`. Approved members may hold member and operations; admins additionally hold membership; a pending member holds member, for their own profile only (`get_my_profile` and `update_my_profile`); rejected, inactive or profile-less users hold none. Tokens never carry a scope the live role doesn't permit (intersection at issuance and refresh), and each call re-checks the live role on top.

The Registry's scope check distinguishes two cases:

- The token **lacks a scope the role could hold** - a *step-up*: HTTP 403 with `WWW-Authenticate: Bearer error="insufficient_scope", scope="..."`, so the client can re-authorize.
- The role can **never** hold the scope - the check passes and the role check yields an `isError` tool result, so the client doesn't loop through re-authorization it cannot satisfy.

## Tool contract

Each tool module `use McEmcomm.MCP.Tool` and implements the `McEmcomm.MCP.Tool` behaviour: `name/0`, `title/0`, `description/0`, `input_schema/0`, `output_schema/0`, `annotations/0`, `required_scope/0`, `required_role/0` (`:pending`, `:member` or `:admin`), and `run(args, context)`. The macro imports `McEmcomm.MCP.Tools.Support` and aliases `Context` and `Schemas`.

- Names are `snake_case`, at most 30 characters, unique.
- `annotations/0` uses `Tool.read_only/0` or `Tool.write/1` (`destructive:`, `idempotent:`); `Tool.definition/1` adds the `title` annotation for `tools/list`.
- Schemas are built with the helpers in `McEmcomm.MCP.Schemas` (`object/2`, `id/1`, `string/2`, `nullable/2`, `page/2`, `no_arguments/0`, shared record shapes such as `net/0`, `checkin/0`, `operation/0`, `operation_route/0`, `tactical_assignment/0`, `nearest_station/0`, `member/0`). `nullable/2` is expressed as `anyOf` of single-type branches rather than `type: [..., "null"]`, because several MCP clients read `type` as one string. Composite shapes (`operation`, `nearest_station`, `directory_page`, `member`) extend a base object by merging properties and appending to `required`.
- `McEmcomm.MCP.Tools.Present` is the other half of each output schema: it projects context structs into the exact string-keyed maps those schemas describe (`net/1`, `checkin/1`, `nearest_station/1`, `operation/1`, `operation_route/2`, `tactical_assignment/1`, `directory_member/1`, ...). It is also where PII is bounded: member-tier views omit addresses, coordinates and emergency contacts, sightings use the member projection only (even for admins, so `email` and `call_sign` are null unless the submitter is an approved member), and the full `member/2` view is for admin tools. Output schemas use `additionalProperties: false`, so adding a field to a presenter without adding it to `Schemas` makes the call fail as a server-bug tool error.
- `Tools.Support` gives `approved_member/1` (an admin with no approved member profile gets an actionable error for net logging, attendance, tactical call sign and license sync tools), `own_profile/1` (also accepts a pending member's own profile), `fetch/3` (uniform "<noun> <id> was not found." or "<noun> id must be an integer."), `fetch_checkin/2`, `fetch_attachment/2` and `fetch_location/2` (find a child among those of a loaded net or operation, so an id that belongs to another one is refused), `page/4` (cursor pagination as `{key => items, "next_cursor"}`; a bad cursor is a tool error asking the caller to restart, unlike `tools/list` where it is `-32602`), `parse_datetime/2`, `parse_date/2`, `to_point/1`, `take_attrs/2`, and `format_error/1` (strings pass through, changesets become one `Validation failed:` sentence, and known atoms such as `:illegal_transition`, `:ended` (a net that has ended), `:not_approved`, `:not_correctable`, `:position_held`, `:operation_ended`, `:not_started` (attendance before the operation begins) and `:not_on_net` get friendly text; other atoms and terms fall back to a generic "The request failed" message).
- Idempotence is designed in where retries are likely: `end_net` on an ended net is a no-op, and `add_checkin` honours an `idempotency_key`.

### Route, station, and tactical call sign tools

These tools were added for GPX routes (§31), nearest-station ranking (§32) and tactical call signs (§33). All are thin adapters; the logic lives in `Net`, `Operations`, `Storage` and `TacticalCallSign`.

| Tool | Scope / role | Behaviour |
| --- | --- | --- |
| `nearest_stations` | `emcomm:member` / member, read-only | Ranks who is nearest a place by straight-line distance. Takes exactly one of `net_id` or `operation_id`. With `net_id` (an on-air net; an ended one is refused) the place is exactly one of `location_id`, `default_location_id` or `point`. With `operation_id` the place must be a `location_id` of that operation, and it ranks stations on every net on the air for it or, when there is none, approved members by home location; `ranked_by` says which. `limit` defaults to 10, max 50; `distance_m` and `distance_mi` come with each result, and `unlocated_count` counts those that could not be ranked. |
| `list_op_routes` | `emcomm:operations` / member, read-only | Pages an operation's GPX-derived routes (`name`, `length_m`, `position`, and the source attachment). The route line itself is never sent. |
| `get_op_attachment_url` | `emcomm:operations` / member, read-only | Returns `Storage.presign_download_url/1` for an attachment of that operation, with `expires_in_seconds` from `Storage.download_url_ttl_seconds/0`. An attachment id belonging to a different operation is "no attachment". The link works for anyone holding it until it expires, so the description tells the model to fetch promptly and not share it. |
| `set_net_tactical_call_sign` | `emcomm:member` / member, idempotent write | Sets or clears (`null`) the tactical call sign (such as `SAG1`) of a station already checked in to an on-air net, named by its own call sign; needs an approved member profile. Returns the check-in. |
| `set_op_tactical_call_sign` | `emcomm:operations` / **admin**, idempotent write | Plans a tactical call sign for an approved member on an operation (or removes it with `null`, always allowed) and returns the operation's whole plan. The member takes it when checking in to a net assigned to the operation. |

`add_checkin` also accepts an optional `tactical_call_sign`, and `Present.checkin/1` and `get_op` (`tactical_call_signs`) expose them. Uniqueness is enforced by the contexts, not the tools: a name already on the air is refused ("already in use on this net by ...") and a plan cannot give the same name twice on an operation. Tool descriptions tell the model to refer to a station by its tactical call sign first and its call sign second.

### Supported schema subset

`McEmcomm.MCP.Schema` is a hand-rolled validator for the JSON Schema 2020-12 subset the tools use: `type` (single or list), `anyOf`, `enum`, `const`, `required`, `properties`, `additionalProperties: false`, `items`, `minimum`, `maximum`, `minLength`, `maxLength`, `minItems`, `maxItems`. Keywords such as `description`, `format`, `default`, `title` are ignored, so a `format: date-time` is documentation only and the tool must parse the value (e.g. `Support.parse_datetime/2`). Integer type accepts whole floats. `anyOf` reports a combined "must be X or Y" message (the nullable pattern). Using any keyword outside this list will silently not be enforced.

## Rate limiting

`McEmcomm.MCP.RateLimiter` is a fixed-window counter on a public named `:ets` table, one counter per `{key, current_minute}`, started in the application supervision tree. `check/3` returns `:ok` while the count is at most the limit, else `{:error, retry_after_seconds}`. A GenServer sweeps past-window counters each minute.

`McEmcommWeb.Plugs.MCPRateLimit` applies it twice on `/mcp`: first per client IP before authentication (the address from `McEmcommWeb.ClientIP.from_conn/1`: `CF-Connecting-IP` from a loopback peer such as the stage's `cloudflared`, else `conn.remote_ip`; `X-Forwarded-For` is never consulted here), then per token id after authentication so one credential can't spend another's budget. Over limit returns HTTP 429 `rate_limited` with `Retry-After`. The OAuth endpoints and `.well-known` documents use the IP key only. The limit is `MC_EMCOMM_MCP_RATE_LIMIT` requests per minute (default 120; effectively unlimited in test). Counters are node-local and start empty after a restart: an abuse brake, not a quota.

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
| `MC_EMCOMM_MCP_RESOURCE_URL` | Canonical `/mcp` URL and required token audience | public origin + `/mcp` |
| `MC_EMCOMM_OAUTH_ISSUER` | Authorization server issuer | public origin |
| `MC_EMCOMM_MCP_RATE_LIMIT` | Requests per minute per IP on every connector route, and per token on `POST /mcp` | 120 |
| `MC_EMCOMM_MCP_ACCESS_TOKEN_TTL` / `..._REFRESH_TOKEN_TTL` / `..._AUTH_CODE_TTL` | Token lifetimes in seconds | 900 / 2592000 / 60 |

## Adding or changing a tool

See [Adding an MCP Tool](../workflows/adding-an-mcp-tool.md) for the full recipe. In short:

1. Create a module under `lib/mc_emcomm/mcp/tools/` that `use McEmcomm.MCP.Tool`, with schemas from `Schemas` and a `run/2` that calls an existing context function. Add a new context function first if one is missing; do not put business rules in the tool. `mix credo` refuses `McEmcomm.Repo` and `Ecto.Query` there (`MC0001`).
2. Choose `required_scope/0` from `Scopes` and `required_role/0` (`:admin` for admin-only writes). Return `{:error, string | changeset | atom}` for refusals and add a `format_error/1` clause for a new atom.
3. Add the module to `@tools` in `Registry`, inside the comment group for its area. Never reorder existing entries: the relative order of the tools clients have already cached must stay the same.
4. Keep `output_schema/0` honest: a result that fails it is converted to an error for the user.
5. Test it through `Registry.call/3`, in `test/mc_emcomm/mcp/tools_test.exs` or a file for its feature beside it, and add the tool to the table in `test/mc_emcomm/mcp/tool_catalog_test.exs`, which fails for a tool whose scope, role and effect are not written down.

Changing an existing tool's schema changes what clients cached from `tools/list`; prefer additive, optional arguments.

## Tests

`test/mc_emcomm/mcp/tools_test.exs` drives tools through `Registry.call/3` with contexts built from real fixture users, exactly as the transport does, so scope, live role, argument validation and output-schema conformance are all exercised. Notable cases:

- Net lifecycle (`start_net` -> `add_checkin` -> `list_net_checkins` -> `end_net`), location name resolution, `idempotency_key`, and unknown ids reported as tool errors, not crashes.
- Cursor pagination across 55 assets (50 + 5).
- **§31 routes and attachments**: `import_gpx` is run with `StorageMock` (Mox) to create routes, `list_op_routes` returns the exact route map, `get_op_attachment_url` signs only attachments of that operation (expiry 300 seconds), and neither serves an account without an approved membership.
- **§32 `nearest_stations`**: ranking by default location and by point, `unlocated_count`, and refusals for an ambiguous (zero or several targets), foreign-operation, unknown or ended target.
- **§33 tactical call signs**: naming at check-in, duplicate refusal, rename/clear via `set_net_tactical_call_sign`, ranked output under the tactical name, "no open check-in" and "has ended" errors, and the admin-only operation plan that members read through `get_op` and that is applied when they check in to the operation's net.
- Role splits: members read and admins write; admins without a member profile can read nets but not start them; pending members can read and update their own profile but cannot search the directory.
- **Scope enforcement:** a token with only `emcomm:member` calling `list_ops` returns `{:error, {:insufficient_scope, "emcomm:operations"}}`; every tool but their own profile denies a pending member even holding all scopes; every `:admin` tool denies an approved member; every tool's scope is one the server issues, names are at most 30 characters and unique.

Newer features have their own files beside it, written the same way: `net_checkin_tools_test.exs` (net control, check-out, editing), `net_session_tools_test.exs` (past nets, rename, keyword, operation), `copy_op_tool_test.exs`, `update_op_location_tool_test.exs`, `waypoint_tools_test.exs` and `position_tools_test.exs`.

## Failure and invariant summary

- Missing/invalid token: 401 with challenge. Rate limited: 429 plus `Retry-After`. Wrong Origin: 403.
- Legacy or mismatched protocol/headers: `-32022` / `-32020`, never served.
- Missing scope the role could hold: 403 step-up. Wrong role, bad args, business refusal, tool crash, or bad output: HTTP 200 with `isError: true`.
