---
type: workflow
title: "Workflow: Claude Connects to the Connector"
description: End-to-end trace of how an MCP client such as Claude discovers the /mcp connector from a 401 challenge, registers dynamically, gets user consent, exchanges a PKCE code for audience-bound tokens, rotates refresh tokens, and makes its first authenticated tools/call.
tags: [mcp, oauth, authorization, pkce, dynamic-client-registration, refresh-token, workflow]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-31T20:05:15.603Z
sources:
  - id: openwiki-source-61814a5e5d63d23d3b866ce8
    resource: repo://.claude/skills/test-mcp-connector/SKILL.md
  - id: openwiki-source-f317ee207e1653d2033c81a4
    resource: repo://CONTRIBUTING.md
  - id: openwiki-source-38ca375f9331df4d8322eba6
    resource: repo://lib/mc_emcomm_web/controllers/oauth_controller.ex
  - id: openwiki-source-771dd8f0eb19700d2d8e532d
    resource: repo://lib/mc_emcomm_web/live/oauth_live/consent.ex
  - id: openwiki-source-d5832dded96571e1255f5dbd
    resource: repo://lib/mc_emcomm_web/mcp/transport.ex
  - id: openwiki-source-969c5bb5892214aa1f98a20e
    resource: repo://lib/mc_emcomm_web/plugs/mcp_auth.ex
  - id: openwiki-source-c440261b7012131fce595b92
    resource: repo://lib/mc_emcomm_web/router.ex
  - id: openwiki-source-47480a34eee86ced6350c985
    resource: repo://lib/mc_emcomm/mcp/tools/create_op.ex
  - id: openwiki-source-0cd7d01eecd5385fcd454e48
    resource: repo://lib/mc_emcomm/mcp/tools/record_op_attendance.ex
  - id: openwiki-source-f0afe76aa9dbdb89f1e3f95f
    resource: repo://lib/mc_emcomm/mcp/tools/registry.ex
  - id: openwiki-source-f893e9bcfa12803b351c4f87
    resource: repo://lib/mc_emcomm/mcp/tools/search_members.ex
  - id: openwiki-source-1ff87e6b492f6303ff8d003f
    resource: repo://lib/mc_emcomm/mcp/tools/update_op.ex
  - id: openwiki-source-c054b92f71c0cd9ce3583dfb
    resource: repo://lib/mc_emcomm/oauth.ex
  - id: openwiki-source-13b30c76028374c4f30010ab
    resource: repo://lib/mc_emcomm/oauth/authorization_codes.ex
  - id: openwiki-source-4ca3b258c00b743788b7e078
    resource: repo://lib/mc_emcomm/oauth/authorization_request.ex
  - id: openwiki-source-66e49369d62075f903918c80
    resource: repo://lib/mc_emcomm/oauth/clients.ex
  - id: openwiki-source-b9a5a515382b1477fea27ad9
    resource: repo://lib/mc_emcomm/oauth/pkce.ex
  - id: openwiki-source-f51569143a29794cae9000c6
    resource: repo://lib/mc_emcomm/oauth/scopes.ex
  - id: openwiki-source-2ddd73aab536ce75e9fa9a7f
    resource: repo://lib/mc_emcomm/oauth/tokens.ex
  - id: openwiki-source-954495f7a92f7ea3e08d6185
    resource: repo://lib/mc_emcomm/retention_scrubber.ex
  - id: openwiki-source-c193d40a6466211099cf8338
    resource: repo://SPEC.md
  - id: openwiki-source-9eaa85b91d7cf177cac967eb
    resource: repo://test/mc_emcomm_web/controllers/oauth_controller_test.exs
  - id: openwiki-source-4bfe8defae8b996894b5322f
    resource: repo://test/mc_emcomm/mcp/tools_test.exs
generated: { by: "claude-code", at: "2026-12-31T20:05:15.603Z" }
---

# Workflow: Claude Connects to the Connector

This page follows one connection attempt from the first unauthenticated request to the first successful `tools/call`. The pieces are documented separately in [MCP Connector](../integrations/mcp-connector.md) (the `/mcp` resource server) and [OAuth Authorization Server](../integrations/oauth-authorization-server.md) (the `McEmcomm.OAuth.*` modules); this page is the connective narrative. The app is both the resource server and its own authorization server, so every hop below stays in the same codebase and database. For how these steps are tested, see [MCP Testing](../testing/mcp-testing.md).

The connector is always on; there is no switch that disables the flow. Every JSON route in it goes through the router's `:mcp_api` pipeline, `MCPCors` and an IP-keyed `MCPRateLimit` (`lib/mc_emcomm_web/router.ex`).

## The whole sequence

```mermaid
sequenceDiagram
    participant C as MCP client (Claude)
    participant M as POST /mcp
    participant O as OAuthController
    participant B as Browser
    participant L as OAuthLive.Consent
    participant DB as Database

    C->>M: tools/call with no token
    M-->>C: 401 WWW-Authenticate with resource_metadata URL
    C->>O: GET /.well-known/oauth-protected-resource
    O-->>C: resource and authorization_servers
    C->>O: GET /.well-known/oauth-authorization-server
    O-->>C: endpoints, S256, grant types
    opt client without a metadata document URL
        C->>O: POST /oauth/register (redirect_uris)
        O->>DB: insert client (secret stored as digest)
        O-->>C: 201 client_id
    end
    C->>B: open /oauth/authorize with PKCE challenge and resource
    B->>L: GET /oauth/authorize (login first if anonymous)
    L->>L: validate request, intersect scopes with live role
    B->>L: Approve
    L->>DB: insert single-use code, 60 s
    L-->>B: redirect to redirect_uri with code, state, iss
    B->>C: callback delivers code
    C->>O: POST /oauth/token authorization_code plus code_verifier
    O->>DB: redeem code FOR UPDATE, issue access and refresh pair
    O-->>C: access_token, refresh_token, expires_in 900
    C->>M: tools/call with Bearer token
    M->>DB: verify token hash, audience, expiry
    M-->>C: 200 tool result
    C->>O: POST /oauth/token refresh_token (after expiry)
    O->>DB: revoke old, issue new pair in same family
    O-->>C: rotated tokens
```

Caption: the full discovery, registration, consent, token, first-call, and refresh sequence between a client, the `/mcp` endpoint, the OAuth controller, and the consent LiveView.

## 1. Discovery: a 401 that points at metadata

The client has only the connector URL, which must equal `MC_EMCOMM_MCP_RESOURCE_URL`. `POST /mcp` runs through the `:mcp_auth` pipeline, `McEmcommWeb.Plugs.MCPAuth` and then a per-token rate limiter. With no `Authorization` header (or a malformed or unknown bearer token) the plug halts with 401 and a `WWW-Authenticate: Bearer resource_metadata="<issuer>/.well-known/oauth-protected-resource"` challenge. An invalid token adds `error="invalid_token"`. The body never reveals whether the token ever existed, and the response is `Cache-Control: no-store`.

The client then fetches the RFC 9728 protected resource document, served at both `/.well-known/oauth-protected-resource` and the `/mcp`-suffixed path because clients probe both. It names the `resource` and the `authorization_servers` (the issuer). From there it fetches the RFC 8414 document at `/.well-known/oauth-authorization-server`, which lists the authorize, token, register, and revoke endpoints and advertises `S256` as the only PKCE method, the `authorization_code` and `refresh_token` grants, `authorization_response_iss_parameter_supported`, and `client_id_metadata_document_supported`. Both documents are public JSON with `Cache-Control: public, max-age=300`. CORS preflights (`OPTIONS`) for these routes are answered 204 by `OAuthController.preflight`, with the headers supplied by `MCPCors` (browser-based clients like the Inspector depend on this).

## 2. Identifying the client

A client that publishes a metadata document uses that document's `https` URL as its `client_id` and skips registration; Claude's hosted connector does this. The server reads the document only when the consent screen opens, and the token and revocation endpoints take such a client as public without fetching anything. [OAuth Authorization Server](../integrations/oauth-authorization-server.md) has the rules for the URL and the document.

Any other client registers dynamically. It posts RFC 7591 metadata to `POST /oauth/register`. `OAuthController.register` drops any client-supplied `client_id` or `client_secret`, then calls `Clients.register/1`, which applies defaults (`client_secret_basic`, grant types `authorization_code` and `refresh_token`, response type `code`) and validates the redirect URIs against the allowlist: the configured Claude callback URLs, or an `http` loopback URI (`127.0.0.1`, `localhost`, `::1`) on any port with no fragment. The server generates the `client_id`. For a confidential client it also generates a secret, returns it once with `client_secret_expires_at: 0`, and stores only its SHA-256 digest. A public client (`token_endpoint_auth_method: "none"`) gets no secret and relies on PKCE alone. Success is `201` with `no-store`.

Failures are `400`: a bad or missing `redirect_uris` set is `invalid_redirect_uri`, any other metadata problem (for example `private_key_jwt`) is `invalid_client_metadata`. An optional static client from `MC_EMCOMM_MCP_STATIC_CLIENT_ID`/`_SECRET` bypasses registration and is looked up before the table, for Claude's Advanced settings path.

## 3. Authorization and consent

The client sends the user's browser to `GET /oauth/authorize` with `client_id`, `redirect_uri`, `response_type=code`, `code_challenge` (S256), `resource`, optional `scope`, and `state`. This is the one browser-session route in the flow, behind `:browser` and `:require_authenticated_user`. An anonymous visitor goes through the normal login and is returned with the same query string. CSRF protection is LiveView's own.

`OAuthLive.Consent.mount/3` calls `AuthorizationRequest.validate/1`, which separates two failure classes on purpose:

- **Fatal** (unknown `client_id`, a metadata document that cannot be read or is not acceptable, unregistered `redirect_uri`, or more than 20 document reads a minute by one account): an error page is rendered and the user is never redirected to the unverified address.
- **Redirectable** (not `response_type=code`, `plain` or missing PKCE challenge as `invalid_request`, `resource` not equal to `MC_EMCOMM_MCP_RESOURCE_URL` as `invalid_target`, unknown scope as `invalid_scope`): the browser is redirected to the verified `redirect_uri` with `error`, `error_description`, `state`, and the RFC 9207 `iss`.

The redirect URI must match a registered one exactly, except that a registered loopback URI matches any port (host, path, and query must still match).

If validation passes, the screen shows the client name, the host publishing its metadata document if it has one, the redirect host (with a warning if it is loopback), the scopes that will be granted, and any requested scopes withheld because of the account's tier. Granted scopes are `Scopes.effective/2`: the requested set (empty means all) intersected with what the user's live role permits. Approved members get `emcomm:member` and `emcomm:operations`, admins also `emcomm:membership`, a member waiting for approval gets `emcomm:member` only (and the screen says it reaches just their own profile, `#consent-pending`), and everyone else gets nothing. With nothing grantable, only Deny is offered (a forged `approve` event is treated as deny).

Each granted scope is listed with its text from `Scopes.description/1`. A withheld scope shows only "administrators only" (`emcomm:membership`) or "approved members only" (the other two). The descriptions tell the user:

| Scope | What the consent screen says it covers |
| --- | --- |
| `emcomm:member` | Run and log nets, view and edit your own profile, search the member directory, read the equipment inventory and training catalogs |
| `emcomm:operations` | Read operations with their locations, attachments, RSVPs and attendance; RSVP; mark your own attendance. Administrators may also create and edit operations and record other members' attendance |
| `emcomm:membership` | Administration: approve and manage members, assign leadership positions, maintain the catalogs of equipment, capabilities, courses, certifications and locations |

The text is the same for every user, so an approved member also sees the administrator sentence under `emcomm:operations`. Holding that scope does not give them those abilities; the role check in step 6 does the refusing.

**Approve** calls `AuthorizationCodes.issue/2`, storing a digest of a random code, bound to user, client, `redirect_uri`, PKCE challenge, `resource`, and the granted scopes, expiring after `MC_EMCOMM_MCP_AUTH_CODE_TTL` (60 s). The browser is redirected to the client with `code`, `state`, and `iss`. **Deny** redirects with `access_denied`. Both emit an `[:mc_emcomm, :mcp, :oauth]` telemetry event with `operation: :authorize`.

## 4. Code-for-token exchange

The client posts form-encoded `grant_type=authorization_code`, `code`, `redirect_uri`, `code_verifier`, and optionally `resource` to `POST /oauth/token`. `authenticate_client` accepts HTTP Basic or `client_id`/`client_secret` form fields. A public client must send no secret, a confidential one the matching secret (constant-time digest comparison). An unknown or mis-authenticated client is always **401 `invalid_client`**, so a Claude connection whose registration has vanished re-registers rather than retrying forever.

`AuthorizationCodes.redeem/2` runs in a transaction with a `FOR UPDATE` lock, so a code works exactly once even under concurrent requests. It fails with a single opaque `invalid_grant` (HTTP 400) if the code is unknown, used, expired, issued to a different client, presented with a different `redirect_uri` (exact string match), failing the PKCE check (`BASE64URL(SHA256(verifier))` against the challenge, 43 to 128 character verifier), or given a `resource` that differs from the one it was issued for. On success `Tokens.issue/5` writes two rows in one transaction: an opaque access token (`MC_EMCOMM_MCP_ACCESS_TOKEN_TTL`, 900 s) and an opaque refresh token (`MC_EMCOMM_MCP_REFRESH_TOKEN_TTL`, 30 days), sharing a new `family_id` and both carrying the `audience` (the resource). Only SHA-256 digests are stored. The raw values go back once in a response marked `Cache-Control: no-store` and `Pragma: no-cache`, with `token_type: "Bearer"`, `expires_in`, and `scope`.

## 5. Refresh rotation

When the access token expires, `/mcp` answers 401 `invalid_token` and the client posts `grant_type=refresh_token`. `Tokens.refresh/2` behaves as follows:

| Presented token | Result |
| --- | --- |
| Live refresh token for this client | Old token revoked; new pair issued in the same family; scopes re-intersected against the user's **live** role |
| Already rotated or revoked refresh token for this client | The whole family is revoked (treated as theft) and the grant fails |
| Expired, unknown, wrong client, or access token | `invalid_grant` |
| Live token but the user's role now permits no scopes | Family revoked, `invalid_grant` |

Each refresh first locks the token's family (`lock_family/1`) and reads the token again, so the same token sent twice at once is answered as reuse, and a revocation also takes a pair that is just being issued. A client must therefore send one refresh at a time and keep the newest token.

Every failure is a 400 `invalid_grant`, which tells the client to restart the full authorization. Because the scopes are recomputed on each rotation, demoting a member narrows their connector's access at the next refresh. `POST /oauth/revoke` (RFC 7009) always answers 200 for an authenticated client: revoking a refresh token takes its whole family, revoking an access token affects only that token, and unknown or foreign tokens are ignored. `Tokens.purge_expired/0` and `AuthorizationCodes.purge_expired/0` delete rows that expired more than a day ago; the hourly `RetentionScrubber` calls both (see [OAuth Authorization Server](../integrations/oauth-authorization-server.md)).

## 6. First `tools/call`

The client repeats `POST /mcp` with `Authorization: Bearer <access_token>`. `MCPAuth` hashes the token and calls `Tokens.verify_access/2`, which requires a non-revoked access token, unexpired, whose `audience` equals `MC_EMCOMM_MCP_RESOURCE_URL` byte for byte. The plug then assigns an `McEmcomm.MCP.Context` (the user's live `Accounts.Scope`, the token's scopes, client id, token id) as `:mcp_context`. A refresh token or a token minted for another resource fails here.

`McEmcommWeb.MCP.Transport` then handles the stateless MCP request (`server/discover`, `tools/list`, `tools/call`; details in [MCP Connector](../integrations/mcp-connector.md)). For `tools/call`, `Registry.call/3` runs a fixed pipeline: look the tool up (unknown name is a protocol error), check the tool's `required_scope/0` against the token, check its `required_role/0` (`:member` or `:admin`) against the live account, validate the arguments against `inputSchema`, run the tool as the authenticated user, and validate `structuredContent` against `outputSchema`. The scope check has three outcomes:

- Scope in the token: the pipeline continues, and the live role is checked again by the registry before the tool runs.
- Scope missing but the live role could hold it (`Scopes.permitted?/2`): the registry returns `{:error, {:insufficient_scope, scope}}` and the transport answers HTTP 403 `insufficient_scope` via `MCPAuth.insufficient_scope/2`, with a `WWW-Authenticate` challenge naming the scope, a step-up signal to re-authorize.
- Scope missing and the role can never hold it: the scope check passes through, and the role check then produces an ordinary tool result with `isError: true` ("requires an administrator account" or "requires an approved member account"), so the client does not loop through re-authorization it cannot satisfy.

Each tool declares one scope. The registry's list groups them: net logger, profile and member directory, and equipment/catalog reads use `emcomm:member`; operations tools use `emcomm:operations`, and those that create or edit operations or record others' attendance also require the `:admin` role; membership and leadership position tools and equipment, catalog and location writes use `emcomm:membership`. One tool checks a second scope itself: `search_members` needs only `emcomm:member` for approved members, but listing any other status takes an administrator whose token also has `emcomm:membership`, and is otherwise refused as a tool error. Tool modules and their `required_scope/0` are the source of truth, not the registry comments. Tool-level failures (role, arguments, business rules, raised exceptions, output-schema mismatch) are all `isError: true` results rather than HTTP errors.

## Invariants worth preserving

- Authorization codes and tokens are single-purpose and digest-stored; raw values are never logged.
- Audience binding is exact: the `resource` in the authorization request, the code, the token, and `OAuth.resource_url()` must all agree.
- Scopes are never wider than the live role. They are re-checked at issuance, at every refresh, and on every tool call.
- Only a bad client, its metadata document or a bad redirect URI ever blocks the redirect; everything else is an OAuth error to a verified URI.
- Token and revocation endpoints fail closed with uniform errors (`invalid_client` as 401, `invalid_grant` without saying which check failed).

## Trying it locally

The `test-mcp-connector` skill (`.claude/skills/test-mcp-connector/SKILL.md`; see [Agent Skills](agent-skills.md)) has two ways to exercise the connector against a running development server:

- **Without the flow.** `scripts/mcp.sh login` mints a token for a seeded account through the server with `McEmcomm.OAuth.Tokens.issue/5`, and `call`, `tools` and `inspect` use it. This skips discovery, registration and consent, so it tests tools and the transport and not this workflow.
- **The whole flow.** The MCP Inspector discovers `/.well-known/oauth-protected-resource`, registers itself via `POST /oauth/register` with a loopback redirect, and sends the browser to `/oauth/authorize`, where a person logs in as a seeded member and approves. Its catalog entry for `http://localhost:4000/mcp` must set `"protocolEra": "modern"`; otherwise the Inspector sends `initialize`, which the server refuses with `-32022`. The CLI mode shares the stored token, and `--stored-auth-only` reuses it without a browser.

The Inspector runs through `npx` and needs a current Node; the version pinned in `mise.toml` works. A separate `iex -S mix` cannot be used to mint a token beside a running server, because both bind the metrics port.

## Tests that pin the contract

The registry-side half is pinned by the "scope enforcement" tests in `test/mc_emcomm/mcp/tools_test.exs`: a member-only token calling an operations tool gets `{:error, {:insufficient_scope, "emcomm:operations"}}` while a member tool still works, every tool but the own-profile ones denies a pending member and admin tools deny an approved member even with every scope, an unknown tool is a protocol error, and every declared `required_scope/0` is one of `Scopes.all()`.

`test/mc_emcomm_web/controllers/oauth_controller_test.exs` covers the machine-facing half: both discovery documents (and the `/mcp`-suffixed one), CORS allow and deny by origin, public and confidential registration, allowlist rejection, code redemption with PKCE and audience binding, `no-store` headers, wrong verifier / reused code / inexact redirect as `invalid_grant`, vanished client as 401, Basic and post authentication, the static client, refresh rotation with family revocation on reuse, and revocation answering 200 regardless. See [MCP Testing](../testing/mcp-testing.md) for the surrounding fixtures and the consent LiveView and `/mcp` tests.
