---
type: testing guide
title: Testing the MCP and OAuth Layer
description: How the MCP connector and its OAuth server are tested - the layered suites, the MCPHelpers and OAuthFixtures helpers, transport and header rules, PKCE, refresh rotation and reuse cases, per-tool role and scope denial sweeps, the license sync, attendance, position and nearest_stations tool tests, and the rate limiter and telemetry tests.
tags: [testing, mcp, oauth, exunit, pkce, rate-limiting, telemetry, elixir]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-31T20:05:15.603Z
sources:
  - id: openwiki-source-61814a5e5d63d23d3b866ce8
    resource: repo://.claude/skills/test-mcp-connector/SKILL.md
  - id: openwiki-source-fa15ffc6f9454a0d3c49d23a
    resource: repo://config/test.exs
  - id: openwiki-source-67afb5ab36621375b4149af7
    resource: repo://lib/mc_emcomm_web/plugs/mcp_rate_limit.ex
  - id: openwiki-source-5a0b89229d356d4ad9d06e0e
    resource: repo://lib/mc_emcomm/mcp/cursor.ex
  - id: openwiki-source-3986d97a8a45bbb79e7791dd
    resource: repo://lib/mc_emcomm/mcp/rate_limiter.ex
  - id: openwiki-source-f0afe76aa9dbdb89f1e3f95f
    resource: repo://lib/mc_emcomm/mcp/tools/registry.ex
  - id: openwiki-source-f893e9bcfa12803b351c4f87
    resource: repo://lib/mc_emcomm/mcp/tools/search_members.ex
  - id: openwiki-source-aa92ae410e8bc103d61ca785
    resource: repo://lib/mc_emcomm/prom_ex/mcp_plugin.ex
  - id: openwiki-source-9eaa85b91d7cf177cac967eb
    resource: repo://test/mc_emcomm_web/controllers/oauth_controller_test.exs
  - id: openwiki-source-e557dd9a2a53554609fdb62f
    resource: repo://test/mc_emcomm_web/live/oauth_live/consent_test.exs
  - id: openwiki-source-697ec8c389c908e7ef21308c
    resource: repo://test/mc_emcomm_web/mcp/transport_test.exs
  - id: openwiki-source-cf3f7b9a0dce0fb7f7fc5839
    resource: repo://test/mc_emcomm_web/plugs/mcp_rate_limit_test.exs
  - id: openwiki-source-203a06aa7d44a46db3f37c8b
    resource: repo://test/mc_emcomm_web/telemetry_test.exs
  - id: openwiki-source-ba5129b070b62b438357cb67
    resource: repo://test/mc_emcomm/mcp/license_sync_tools_test.exs
  - id: openwiki-source-7ec511b76b3b710ccb295e49
    resource: repo://test/mc_emcomm/mcp/position_tools_test.exs
  - id: openwiki-source-ea928fbd27e9b31f8513eb70
    resource: repo://test/mc_emcomm/mcp/protocol_test.exs
  - id: openwiki-source-fc9610d1fd4f8bda35ea4d84
    resource: repo://test/mc_emcomm/mcp/rate_limiter_test.exs
  - id: openwiki-source-2916be18d1271286499d47e4
    resource: repo://test/mc_emcomm/mcp/record_op_attendance_tool_test.exs
  - id: openwiki-source-8e79a2d91b82b589cc7e7fe1
    resource: repo://test/mc_emcomm/mcp/tool_catalog_test.exs
  - id: openwiki-source-4bfe8defae8b996894b5322f
    resource: repo://test/mc_emcomm/mcp/tools_test.exs
  - id: openwiki-source-57b44b74e11b427f671cd4e9
    resource: repo://test/mc_emcomm/oauth/authorization_codes_test.exs
  - id: openwiki-source-881d20ad2d79d40955236740
    resource: repo://test/mc_emcomm/oauth/client_metadata_http_test.exs
  - id: openwiki-source-28a8f464dc1353a791e37cbf
    resource: repo://test/mc_emcomm/oauth/client_metadata_test.exs
  - id: openwiki-source-467f19e9a5c47c97ea0527c8
    resource: repo://test/mc_emcomm/oauth/pkce_test.exs
  - id: openwiki-source-b2f38f22ca81bbf4165446ae
    resource: repo://test/mc_emcomm/oauth/tokens_test.exs
  - id: openwiki-source-070ac2f98c5aae8be3f4b98c
    resource: repo://test/mc_emcomm/prom_ex_mcp_plugin_test.exs
  - id: openwiki-source-24370ec5b84f9bd9b7499cb3
    resource: repo://test/support/fixtures/mc_emcomm_fixtures.ex
  - id: openwiki-source-4115a0a3797247659771c633
    resource: repo://test/support/fixtures/oauth_fixtures.ex
  - id: openwiki-source-05cd7e257c2a2b8ee8c72cd8
    resource: repo://test/support/mcp_helpers.ex
  - id: openwiki-source-84cb3f6a0a8f77cbe1aae9e3
    resource: repo://test/support/mocks.ex
generated: { by: "claude-code", at: "2026-12-31T20:05:15.603Z" }
---

# Testing the MCP and OAuth Layer

The MCP connector (`POST /mcp`, see [MCP Connector and Tool Catalog](../integrations/mcp-connector.md)) and its OAuth server (see [OAuth Authorization Server](../integrations/oauth-authorization-server.md)) are hand-rolled, so there is no library test suite to lean on. The tests prove the protocol rules, token lifecycle and per-tool authorization directly. General conventions (DataCase, ConnCase, fixtures) are in [Test Strategy](./test-strategy.md); the recipe for adding a tool, including its tests, is in [Adding an MCP Tool](../workflows/adding-an-mcp-tool.md).

## Layout: one suite per layer

Each layer is tested at the lowest level that can see its behaviour, and only the transport suite goes through HTTP.

| Layer | Suite | Case style | What it pins down |
| --- | --- | --- | --- |
| JSON-RPC and header rules | `test/mc_emcomm/mcp/protocol_test.exs` | `ExUnit.Case`, pure functions | `Protocol.decode/1`, `validate_headers/3`, `result/1`, `trace_carrier/1`, `http_status/1` |
| Schema subset and cursors | `test/mc_emcomm/mcp/schema_test.exs`, `cursor_test.exs` | pure | The in-repo JSON Schema validator and opaque offset cursors |
| Tools and Registry | `test/mc_emcomm/mcp/tools_test.exs` | `DataCase` | Tools through `Registry.call/3` with real users, and the sweeps over the whole Registry |
| Leadership position tools | `test/mc_emcomm/mcp/position_tools_test.exs` | `DataCase`, `group: :positions` | Create, edit, reorder, assign, vacate and delete, and the refusals that keep `grants_admin` in the browser |
| License sync | `test/mc_emcomm/mcp/license_sync_tools_test.exs` | `DataCase`, `CallsignMock` | Propose then accept, for the caller or by an administrator, and refusal of a stale proposal |
| Recording attendance | `test/mc_emcomm/mcp/record_op_attendance_tool_test.exs` | `DataCase` | An administrator recording another member, once, after the operation starts |
| Tool catalog | `test/mc_emcomm/mcp/tool_catalog_test.exs` | pure | The scope, role and read, write or destructive effect of every tool |
| Running a net | `test/mc_emcomm/mcp/net_checkin_tools_test.exs`, `net_session_tools_test.exs` | `DataCase` | Net control, check-out and editing check-ins; past nets, renaming, the APRS keyword and the net's operation |
| Editing an operation | `test/mc_emcomm/mcp/copy_op_tool_test.exs`, `update_op_location_tool_test.exs`, `waypoint_tools_test.exs` | `DataCase` | Copying, changing a location in place, listing and importing GPX waypoints |
| Transport over HTTP | `test/mc_emcomm_web/mcp/transport_test.exs` | `ConnCase` | Auth challenges, header validation, envelope, CORS, statelessness, `tools/list`, scope step-up |
| Token lifecycle | `test/mc_emcomm/oauth/tokens_test.exs`, `authorization_codes_test.exs`, `pkce_test.exs` | `DataCase` or pure | Hashing, audience, rotation, reuse detection, revocation, code redemption |
| OAuth HTTP endpoints | `test/mc_emcomm_web/controllers/oauth_controller_test.exs` | `ConnCase` | Discovery metadata, registration, token and revoke endpoints |
| Consent screen | `test/mc_emcomm_web/live/oauth_live/consent_test.exs` | LiveView | Granted versus withheld scopes, redirects, error handling |
| Rate limiter | `test/mc_emcomm/mcp/rate_limiter_test.exs`, `test/mc_emcomm_web/plugs/mcp_rate_limit_test.exs` | pure and `async: false` ConnCase | Fixed window arithmetic and 429 behaviour |
| Telemetry | `test/mc_emcomm/prom_ex_mcp_plugin_test.exs`, `test/mc_emcomm_web/telemetry_test.exs` | pure | Metric definitions are well formed |

## Shared helpers

Two support modules under `test/support` keep individual tests short. Reuse them instead of hand-building requests or tokens.

### `McEmcommWeb.MCPHelpers`

Builds MCP 2026-07-28 requests for `POST /mcp`:

- `meta/1` returns the `_meta` block every request must carry (protocol version taken from `Protocol.protocol_version/0`, a client info block and empty capabilities). `request/3` wraps a method, params and id into a JSON-RPC envelope with `_meta` added via `Map.put_new`, so a test can override `_meta` by passing its own.
- `mcp_post/3` sets the default headers `content-type`, `accept`, `mcp-protocol-version`, `mcp-method` and `mcp-name`, deriving the last two from the body. Options: `:token` adds the bearer header, `:headers` merges overrides, and **a `nil` value drops the default header** (this is how tests simulate a missing `Mcp-Method`), and `:raw` sends the string body unencoded (for malformed JSON, batches sent as arrays, or non-JSON content types).
- Conveniences `discover/2`, `list_tools/3`, `call_tool/4`, and result extractors `result/1`, `structured/1` (asserts `isError: false`), and `tool_error/1` (asserts `isError: true` and returns the text).

### `McEmcomm.OAuthFixtures`

Creates OAuth state without going through the browser:

- `public_client_fixture/1` and `confidential_client_fixture/1` register clients through `Clients.register/1`; the latter returns `{client, raw_secret}`.
- `pkce_fixture/0` returns a random verifier and its S256 challenge.
- `authorization_code_fixture/3` mints a code the way the consent screen would, returning `{raw_code, grant}` where `grant` holds everything the token request must repeat, including `code_verifier`. Options override `redirect_uri`, `resource`, `scopes` and `pkce`.
- `tokens_fixture/2` and `access_token_fixture/2` issue a pair via `Tokens.issue/4`. Defaults: client id `"fixture-client"`, audience `OAuth.resource_url()`, and scopes `Scopes.effective([], Scope.for_user(user))` (the full set the user's role may hold). Pass `scopes:` or `audience:` to build narrow or wrong-audience tokens.
- `claude_callback/0` and `loopback_callback/0` return the two redirect URIs used throughout.

### Test configuration

`config/test.exs` fixes the MCP environment (the connector itself is always on): `resource_url` `http://localhost:4002/mcp`, access token TTL 900 s, refresh TTL 30 days, auth code TTL 60 s, a static client (`static-test-client`) and a very high `rate_limit` of 100000 so ordinary suites never trip the limiter. Tests that need different values mutate `Application.put_env(:mc_emcomm, :mcp, ...)` and restore it in `on_exit`; such suites must be `async: false` because the config and the ETS limiter are global.

## Transport rules (`transport_test.exs`)

The transport suite is async and gives every test a member with a valid access token (`setup`). It is the executable specification of the stateless protocol:

- **Authentication.** No token is 401 `unauthorized` with a `WWW-Authenticate: Bearer resource_metadata="<issuer>/.well-known/oauth-protected-resource"` challenge. An unknown token, a wrong-audience token, or a *refresh* token used as a bearer is 401 `invalid_token`. The response body never contains the bearer token.
- **`server/discover`.** Returns `supportedVersions: ["2026-07-28"]`, `capabilities: {"tools": {}}`, `ttlMs` 3,600,000, `cacheScope` `public`, server info in `_meta`, and `Cache-Control: no-store` on the HTTP response.
- **Header validation.** Missing or legacy `MCP-Protocol-Version` is 400 with `-32022` and a data block listing `supported`/`supportedVersions` and the `requested` version. A `_meta` version that disagrees with the header is `-32020`; one that is absent is `-32602`. Missing or mismatched `Mcp-Method`, and missing or mismatched `Mcp-Name` on `tools/call`, are `-32020`. Both headers are mirrored on the response.
- **Envelope.** A notification is 202 with an empty body and needs no metadata headers. Unknown methods (including `initialize`) are 404 `-32601`. Malformed JSON is 400 `-32700` with a `null` id. Batches, JSON-RPC responses and non-JSON content types are 400 `-32600`. An unknown tool name is a protocol error `-32602`, not a tool error.
- **HTTP methods and origins.** `GET` and `DELETE` are 405 with `Allow: POST, OPTIONS`. An unknown `Origin` is 403 with no CORS header, whereas `http://localhost:6274` and `https://claude.ai` are served with an echoed `Access-Control-Allow-Origin` (and `OPTIONS` preflight is 204).
- **`tools/list`.** Deterministic order matching `Registry.all/0` across all pages, `ttlMs` 300,000, and a bogus cursor is `-32602`. The list has more than one page, so the local helper `all_tools/3` follows `nextCursor` to the end; a test that reads only the first page misses the last tools. A sweep over every page asserts that every tool has a title, description, object `inputSchema` and `outputSchema`, boolean `readOnlyHint`/`destructiveHint`/`idempotentHint` annotations, `annotations.title == title`, and a name matching `^[a-z][a-z0-9_]*$` of at most 30 characters (Claude's limits).
- **Statelessness.** Independent connections with nothing shared all succeed, and an `Mcp-Session-Id` request header is ignored and never echoed. A `traceparent` in `_meta` is accepted.

`protocol_test.exs` covers the same rules at the function level, which is the cheapest place to add a new error-code case. It also covers the Base64 sentinel form of `Mcp-Name` (`=?base64?...?=`), which is decoded before comparison and is `-32020` if invalid, that `trace_carrier/1` keeps only W3C string keys (`traceparent`, `tracestate`, `baggage`), and that `http_status/1` maps `-32601` to 404, `-32603` to 500 and everything else to 400.

## OAuth cases

### PKCE and authorization codes

- `pkce_test.exs`: S256 is the only accepted method (`plain` and `nil` are rejected); `verify/2` accepts only the verifier's own challenge; a challenge must be 43 URL-safe base64 characters.
- `authorization_codes_test.exs`: codes are stored hashed (`OAuth.hash/1`) together with user, client, redirect URI, resource and scopes, and expire in about 60 s. Redemption works exactly once and fails with `{:error, :invalid_grant}` for a wrong verifier, an inexact redirect URI (a trailing slash is enough), another client, a mismatched resource, an expired or unknown code. An *omitted* resource is allowed; a mismatched one is not.
- `oauth_controller_test.exs` repeats the important cases through `POST /oauth/token`: a public client redeems with PKCE and receives an audience-bound pair (expires_in 900, `Cache-Control: no-store`, `Pragma: no-cache`); wrong verifier, reused code, or inexact redirect URI is 400 `invalid_grant`; an unknown client is 401 `invalid_client` so the client re-registers; a confidential client must send its secret via post or HTTP Basic; the static configured client works with `client_secret_post`; unsupported and missing `grant_type` give `unsupported_grant_type` and `invalid_request`.
- Registration (RFC 7591) tests cover the public client response (no secret), a confidential registration returning the secret once with `client_secret_expires_at` 0, redirect URIs outside the allowlist refused as `invalid_redirect_uri`, and unsupported auth methods as `invalid_client_metadata`. Discovery tests assert the metadata documents, S256-only challenge methods, and CORS header behaviour.
- `client_metadata_test.exs` covers which URLs and documents are accepted, with `McEmcomm.ClientMetadataMock` for the fetch, and that `Clients.fetch/1` reads nothing. `client_metadata_http_test.exs` runs the real fetcher against a server on loopback: the checked address is the one connected to, no redirect is followed, size and time are capped, and any address that is not public is refused.
- `consent_test.exs` drives the LiveView at `/oauth/authorize`: anonymous visitors are redirected to log in with the full query string preserved in `:user_return_to`; an approved member sees granted scopes (`#consent-granted`) and withheld ones (`#consent-withheld`) and the redirect host; approving redirects with `state` and `iss`, and the resulting code redeems with the original verifier and carries only the granted scopes; denying yields `access_denied` and stores no code; a pending member may approve `emcomm:member` only, for their own profile, while an account without a member profile sees no approve button; admins get every scope; a metadata document client is named with its publishing host, and is refused with an error page when its document is unacceptable; an unknown client or unregistered redirect URI is a dead-end error page and never a redirect, while plain PKCE, a missing challenge, a foreign `resource`, a wrong `response_type` and unknown scopes are redirected back as `invalid_request`, `invalid_target`, `unsupported_response_type` and `invalid_scope` with `state` and `iss`.

### Token lifecycle (`tokens_test.exs`)

The setup issues one pair for client `"c1"` and the tests assert:

- Tokens are opaque and stored hashed; both rows share one `family_id`; the response is a `Bearer` response whose `scope` is `emcomm:member emcomm:operations` for a plain member.
- `verify_access/2` accepts a live access token only for the *exact* audience; `resource_url() <> "/"` is rejected. Refresh tokens, expired tokens (forced by `Repo.update_all` into the past), revoked tokens, garbage and `nil` all return `{:error, :invalid_token}`.
- `refresh/2` **rotates**: the old refresh token gets `revoked_at` and the new one is in the same family.
- **Reuse detection**: presenting an already-rotated refresh token returns `:invalid_grant` and revokes the *whole family*, including the newest access and refresh tokens (`Enum.all?(Repo.all(Token), & &1.revoked_at)`). The controller test checks the same behaviour over HTTP.
- Another client, an access token, or an expired token cannot refresh.
- Scopes are **re-intersected with the live role on refresh**: after an admin moves the member to `:inactive`, refresh fails with `:invalid_grant`.
- `revoke/2`: an access token is revoked alone, a refresh token takes its family; a different client's token or an unknown token is silently ignored (`:ok`). The endpoint answers 200 regardless, except an unknown `client_id` is 401.
- `revoke_user/1`: after a refresh, revoking the user also takes the new pair, and it counts only families that are still live (1, then 0). `test/mc_emcomm/release_test.exs` covers the operator wrapper `Release.revoke_connector_tokens/1`: every client of that member is cut off, other members stay connected, a second run reports 0, and an unknown email returns `{:error, :not_found}`.

## Per-tool authorization and denial tests

`tools_test.exs` (`DataCase`, `async: true`) calls `Registry.call/3` exactly as the transport does, with a hand-built `%McEmcomm.MCP.Context{}` (`scope`, `scopes`, `client_id`, `token_id`). The local `context(user, scopes \\ nil)` helper defaults `scopes` to everything the role may hold (`Scopes.permitted_for/1`); pass an explicit list to simulate a narrow token. `call!/3` asserts `isError: false` and returns `structuredContent`; `error!/3` asserts `isError: true` and returns the text. The top-level `setup` creates an approved member (call sign `W2NET`) and an admin (without a member profile), exposed as `member_ctx` and `admin_ctx`. Data comes from `McEmcomm.McEmcommFixtures` (`member_fixture/1`, `pending_member_fixture/1`, `admin_scope_fixture/0`, `operation_fixture/2`, `operation_attachment_fixture/2`, `default_location_fixture/1`, `asset_fixture/1`, `net_session_fixture/2`, `unique_aprs_keyword/0`, and others); attachment records have no stored object, so object storage is mocked.

```mermaid
flowchart TD
    A["Registry.call"] --> B{"tool exists?"}
    B -- no --> E1["error unknown_tool, HTTP -32602"]
    B -- yes --> C{"required scope in token?"}
    C -- yes --> D{"role allows tool?"}
    C -- no --> F{"could role ever hold scope?"}
    F -- yes --> E2["error insufficient_scope, HTTP 403 step-up"]
    F -- no --> D
    D -- no --> E3["isError result naming administrator or approved member"]
    D -- yes --> G{"arguments valid?"}
    G -- no --> E4["isError result naming the field"]
    G -- yes --> H["run tool, validate output schema"]
```

Order of checks in `Registry.call/3` as exercised by the tests above.

The denial tests encode these rules:

- **Step-up versus tool error.** A token missing a scope the role *could* hold gets `{:error, {:insufficient_scope, "emcomm:operations"}}` from the Registry, and 403 `insufficient_scope` with a `WWW-Authenticate` challenge carrying `scope="emcomm:operations"` and `resource_metadata=` at the transport. A tool the role can never use (a member calling `list_pending_members`) is a normal tool error mentioning "administrator", so clients do not loop through re-authorization.
- **Sweeps over the whole Registry** protect against a new tool forgetting its guard:
  - Every tool but their own profile's denies a pending member, even holding `Scopes.all()`, with text containing "approved member" or "administrator", and an unknown name returns `{:error, :unknown_tool}`.
  - Every tool with `required_role() == :admin` denies an approved member who holds every scope.
  - Every tool's `required_scope()` is in `Scopes.all()`, its role is `:member` or `:admin`, names are at most 30 characters and unique.
- **Per-feature role checks:** members read and admins write operations, assets, catalogs, and locations; `search_members` hides non-approved statuses unless the caller is an admin *and* the token carries the membership scope (a narrow admin token gets "administrators" for `status: "pending"`); an admin without a member profile can read nets but cannot `start_net` (an "approved member profile" error) or `get_my_profile`.
- **Argument and output validation.** Invalid arguments become tool errors naming the field (for example `starts_at must be an ISO 8601`, `ends_at must be after the start time`, or a `"bogus"` property rejected as "not a recognized property"). Success paths are checked against the tool's output schema implicitly, because the Registry converts a schema violation into an `isError` result, so `call!/3` would fail.
- **Behavioural cases.** The suite is organised into `describe` blocks for operation routes and attachment downloads, the net logger, tactical call signs, pagination, operations, the member directory, membership, profile, equipment and catalogs, and scope enforcement. Highlights:
  - *Net logger:* the `start_net` → `add_checkin` → `list_net_checkins` → `end_net` flow (ending twice is idempotent, checking in after the end is refused), location name resolution against catalog and operation locations (an unknown name lists the valid ones), `idempotency_key` on `add_checkin` (a repeated key returns the same row; `Net.check_in/2` is also tested without an MCP context), and `nearest_stations`, described under [Ranking from a net or an operation](#ranking-from-a-net-or-an-operation).
  - *Tactical call signs:* naming at check-in, uniqueness among stations on the air, renaming and clearing with `set_net_tactical_call_sign`, and admin-only planning with `set_op_tactical_call_sign` (members read the plan through `get_op`; a planned name is applied when the member checks in to the operation's net; duplicates and non-approved members are refused).
  - *Operation routes and attachments:* `list_op_routes` and `get_op_attachment_url` use GPX routes imported from `gpx_fixture/1` and a Mox `StorageMock` (`verify_on_exit!`) for the stored object and the presigned URL (300 s). An attachment belonging to another operation is not signed, and an account with no approved membership is denied.
  - *Operations and members:* admin-only operation CRUD with date-window validation, RSVP (refused once the operation has ended) and caller-only attendance, member invitation and status transitions with audit entries, the removed `list_members` tool answering `{:error, :unknown_tool}` (replaced by `search_members`), and privacy projections (sighting results never include `remote_ip` or `user_agent`, the exact key set is asserted, and `email` and `call_sign` turn null for members and admins alike once the submitter is no longer approved).
- **Pagination.** List tools return pages of 50 with opaque `next_cursor` values (55 assets gives 50 then 5); a garbage cursor such as `"junk"` is an error mentioning "cursor". `search_members` pages by directory page number, so its cursor must be an offset that is a multiple of 50: a cursor encoded for offset 7 is rejected like garbage, while a well-formed cursor past the end (offset 100) returns an empty page with a `nil` `next_cursor`. `cursor_test.exs` covers the codec itself.

When adding a tool, the sweeps pick it up automatically; add a focused describe block, or a test file for its feature, only for its behaviour, its argument errors and its role boundary. Also add its name to `@catalog` in `tool_catalog_test.exs`: that test compares the whole Registry with a written-down map of scope, role and effect (read, write or destructive, from the annotations), so it fails until the new tool is listed. The same file requires `openWorldHint` to be false on every tool.

## Feature tool suites

### Ranking from a net or an operation

`nearest_stations` takes exactly one of `net_id` or `operation_id`. The tests in the "net logger" block of `tools_test.exs` pin down what each one ranks:

| Call | Ranked | Asserted result |
| --- | --- | --- |
| `net_id` | Stations on that net | `ranked_by` is `stations_on_air`, `net` is set, `members` is empty; a station without a position is counted in `unlocated_count` |
| `operation_id` with its nets on the air | Stations on all of those nets | `stations_on_air`, `net` is `nil`, `nets` lists each one; home locations are never mixed in |
| `operation_id` with none of its nets on the air | Approved members by home location | `home_locations`, `stations` is empty, planned tactical call signs are included; a net on the air that is not the operation's does not count |

- Once the operation's nets end, the same call falls back to home locations. Pending members are left out, and approved members with no home location are counted in `unlocated_count`.
- The exact key set of a ranked member is asserted (`call_sign`, `distance_m`, `distance_mi`, `id`, `name`, `tactical_call_sign`), so adding home coordinates to it would fail the test.
- With `net_id` the place is exactly one of a default location, an operation location or a raw point. Zero or two places, a location of an operation the net is not assigned to, an unknown id, and an ended net are refused.
- With `operation_id` the place must be one of that operation's own locations, named with `location_id`. A default location or a raw point is refused.

### License sync

`license_sync_tools_test.exs` stubs `McEmcomm.CallsignMock` with a person from `McEmcomm.CallsignFixtures`, so no lookup service is contacted. Its cases cover the two-step contract:

- `propose_my_sync` and `propose_member_sync` return a `proposal_id` and a list of changes with `from` and `to`; proposing saves nothing. `accept_my_sync` and `accept_member_sync` save only the named `fields`.
- An accept is refused as "out of date" when the id is wrong, when the same accept is repeated, or when the license record has changed since, even in a field that was not asked for.
- Naming a field with no proposed change refuses the whole call and saves nothing; an empty `fields` list is an argument error.
- The member variants are for administrators only, and only approved members can be synced. An administrator without a member profile cannot use the `my` variants.

### Recording attendance

`record_op_attendance_tool_test.exs` covers the administrator's counterpart to `mark_op_attendance`:

- The administrator needs no member profile. The record has source `admin`, and repeating the call returns the same record.
- A member who already marked themselves keeps their own record, with source `manual`.
- Unknown ids, a member who is not approved, an operation that has not started, and a caller who is not an administrator are refused.

### Leadership positions

`position_tools_test.exs` runs in the `:positions` test group and covers:

- **Holders.** Assigning replaces the current holder and vacating leaves none. Both can be repeated safely, and neither touches another position. Only an approved member can be assigned.
- **Deleting.** `delete_position` works only on a vacant position; the refusal names `vacate_position`.
- **Ordering.** `reorder_positions` takes every position id exactly once. An empty, partial, duplicated or unknown list changes nothing and points to `list_positions`. A name or sort order already in use is refused as "taken".
- **`grants_admin`.** It can be neither set nor cleared. A position that grants it cannot be assigned, vacated or deleted through a tool, and the refusal names `/admin/positions`; it can still be renamed and reordered.

## Rate limiter

- `rate_limiter_test.exs` (async, pure) calls `RateLimiter.check(key, limit, now_ms)` with an explicit clock and a unique key. It shows a fixed 60 s window: with limit 2, the third call in the window returns `{:error, retry_after}` in whole seconds (58 at +2 s, 1 at +59.5 s), a new window starts clean, and distinct keys are independent.
- `mcp_rate_limit_test.exs` is `async: false`: it lowers `:rate_limit` to 2, calls `RateLimiter.reset/0` before and after, then hits `/.well-known/oauth-authorization-server`. The third request from one address is 429 `rate_limited` with `Retry-After` between 1 and 60; a request carrying a different `cf-connecting-ip` header has its own budget (the plug keys by `McEmcommWeb.ClientIP.from_conn/1`, and the test conn's peer is loopback, so the header is trusted as it would be from `cloudflared`). The address-resolution rules themselves, including the loopback check for `CF-Connecting-IP`, are covered by `test/mc_emcomm_web/client_ip_test.exs`. It exercises only the IP-keyed OAuth endpoints; the token-keyed `/mcp` path is not covered by a dedicated test.

## Telemetry tests

- `prom_ex_mcp_plugin_test.exs` asserts that `McEmcomm.PromEx.MCPPlugin.event_metrics/1` declares exactly five metrics (request count and duration, tool call count and duration, OAuth operation count), all on `[:mc_emcomm, :mcp, ...]` events with list tags, and that the plugin is registered in `McEmcomm.PromEx.plugins/0`. The test does not fire events or check label values, so changing event names or tags in the transport, Registry (`:telemetry.span` on `[:mc_emcomm, :mcp, :tool]`) or OAuth code needs its own manual check.
- `telemetry_test.exs` checks that every `McEmcommWeb.Telemetry.metrics/0` entry is a valid `Telemetry.Metrics` struct with an event name and tags, and that repo metrics use the configured telemetry prefix.
- For the dashboards and exporter see [Observability and Health](../operations/observability-and-health.md).

## Trying the connector by hand

ExUnit holds the behaviour that must stay true. To see a real answer from a running development server, use the `test-mcp-connector` skill (`.claude/skills/test-mcp-connector/SKILL.md`). Its `scripts/mcp.sh` mints a token for a seeded account through the server, keeps it in a private file without printing it, and offers `login`, `tools` (which follows `nextCursor` over every page), `call`, `inspect` and `logout`. The skill also has a net smoke test, a table of what each HTTP and JSON-RPC error means, and the browser sign-in with the MCP Inspector. End every net it starts and log out afterwards.

## Writing new tests: practical rules

1. Prefer `Registry.call/3` with a `Context` for tool behaviour and reserve `mcp_post/3` for protocol or HTTP-level concerns.
2. Use `OAuthFixtures` tokens rather than running the browser flow, except in the consent and controller suites that are testing the flow itself.
3. To test a missing header, pass `headers: %{"name" => nil}`; to test a bad body, use `raw: true`.
4. Mark a suite `async: false` whenever it changes `:mcp` application config or touches the shared ETS limiter, and restore state in `on_exit`.
5. Build a narrow token with `scopes: [...]` on the fixture (transport) or the second argument of `context/2` (tools) to test step-up.
6. Time-dependent cases (expiry) are forced by `Repo.update_all` on `expires_at`, not by sleeping; rate limiter cases pass an explicit `now_ms`.
