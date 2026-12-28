---
type: integration
title: OAuth 2.1 Authorization Server
description: The hand-rolled OAuth 2.1 authorization server built into the app for the MCP connector. It covers discovery documents, dynamic client registration, redirect URI rules, S256-only PKCE, the consent LiveView, code and token lifecycle, refresh rotation with reuse detection, scope and role intersection, and hashed storage.
tags: [oauth, mcp, authorization-server, pkce, security, tokens, liveview]
verified:
  - by: openwiki/0.11.0
    at: 2026-12-28T18:47:51.315Z
sources:
  - id: openwiki-source-623d21656e31ebf3d3869697
    resource: repo://config/runtime.exs
  - id: openwiki-source-38ca375f9331df4d8322eba6
    resource: repo://lib/mc_emcomm_web/controllers/oauth_controller.ex
  - id: openwiki-source-771dd8f0eb19700d2d8e532d
    resource: repo://lib/mc_emcomm_web/live/oauth_live/consent.ex
  - id: openwiki-source-969c5bb5892214aa1f98a20e
    resource: repo://lib/mc_emcomm_web/plugs/mcp_auth.ex
  - id: openwiki-source-c440261b7012131fce595b92
    resource: repo://lib/mc_emcomm_web/router.ex
  - id: openwiki-source-c054b92f71c0cd9ce3583dfb
    resource: repo://lib/mc_emcomm/oauth.ex
  - id: openwiki-source-13b30c76028374c4f30010ab
    resource: repo://lib/mc_emcomm/oauth/authorization_codes.ex
  - id: openwiki-source-4ca3b258c00b743788b7e078
    resource: repo://lib/mc_emcomm/oauth/authorization_request.ex
  - id: openwiki-source-4389b0276ab9349b3bd84fd6
    resource: repo://lib/mc_emcomm/oauth/client_metadata.ex
  - id: openwiki-source-b48491ba41ae1923e496adb5
    resource: repo://lib/mc_emcomm/oauth/client.ex
  - id: openwiki-source-66e49369d62075f903918c80
    resource: repo://lib/mc_emcomm/oauth/clients.ex
  - id: openwiki-source-b9a5a515382b1477fea27ad9
    resource: repo://lib/mc_emcomm/oauth/pkce.ex
  - id: openwiki-source-f51569143a29794cae9000c6
    resource: repo://lib/mc_emcomm/oauth/scopes.ex
  - id: openwiki-source-3aad381675b0d41e4e466c54
    resource: repo://lib/mc_emcomm/oauth/token.ex
  - id: openwiki-source-2ddd73aab536ce75e9fa9a7f
    resource: repo://lib/mc_emcomm/oauth/tokens.ex
  - id: openwiki-source-a21487de0348af808875a97c
    resource: repo://lib/mc_emcomm/release.ex
  - id: openwiki-source-954495f7a92f7ea3e08d6185
    resource: repo://lib/mc_emcomm/retention_scrubber.ex
  - id: openwiki-source-c193d40a6466211099cf8338
    resource: repo://SPEC.md
  - id: openwiki-source-e557dd9a2a53554609fdb62f
    resource: repo://test/mc_emcomm_web/live/oauth_live/consent_test.exs
  - id: openwiki-source-28a8f464dc1353a791e37cbf
    resource: repo://test/mc_emcomm/oauth/client_metadata_test.exs
  - id: openwiki-source-4b3d1b4cf7f81b5e98ee528b
    resource: repo://test/mc_emcomm/oauth/scopes_test.exs
  - id: openwiki-source-b2f38f22ca81bbf4165446ae
    resource: repo://test/mc_emcomm/oauth/tokens_test.exs
  - id: openwiki-source-5138e7e978c50138b44e7375
    resource: repo://test/mc_emcomm/release_test.exs
  - id: openwiki-source-e4ed56ee732f6bf5a283213c
    resource: repo://test/mc_emcomm/retention_scrubber_test.exs
  - id: openwiki-source-20e5af8cbe5e70d17cb54a6e
    resource: repo://test/mc_emcomm/state_race_test.exs
generated: { by: "openwiki/0.11.0", at: "2026-12-28T18:47:51.315Z" }
---

# OAuth 2.1 Authorization Server

The app embeds a minimal OAuth 2.1 authorization server whose only purpose is to let MCP clients (Claude hosted connectors, Claude Code, MCP Inspector) obtain bearer tokens for the `/mcp` endpoint described in [MCP Connector](mcp-connector.md). It is hand-rolled in the `McEmcomm.OAuth` namespace rather than built on an OAuth library. It implements only the subset MCP clients use: authorization code with PKCE (S256 only), resource indicators (RFC 8707), dynamic client registration (RFC 7591), client ID metadata documents, token revocation (RFC 7009), and the RFC 8414 / RFC 9728 metadata documents. The end-to-end user journey is in [MCP Authorization Flow](../workflows/mcp-authorization-flow.md); general hardening context is in [Security Hardening](../concepts/security-hardening.md).

## Layout and entry points

| Concern | Module | Notes |
|---|---|---|
| Config, discovery docs, redirect/origin policy, hashing | `McEmcomm.OAuth` (`lib/mc_emcomm/oauth.ex`) | Reads `config :mc_emcomm, :mcp` |
| Machine-facing endpoints | `McEmcommWeb.OAuthController` | JSON only: metadata, register, token, revoke, CORS preflight |
| Browser-facing consent | `McEmcommWeb.OAuthLive.Consent` | LiveView at `GET /oauth/authorize` |
| Authorize query validation | `McEmcomm.OAuth.AuthorizationRequest` | Splits fatal from redirectable errors |
| Clients | `McEmcomm.OAuth.Clients` / `Client` | Dynamic clients, metadata document clients, and an optional static client |
| Client metadata documents | `McEmcomm.OAuth.ClientMetadata` (`.HTTP`, `.Address`) | Which URLs are fetched, how, and which documents are accepted |
| Codes | `McEmcomm.OAuth.AuthorizationCodes` | Issue and single-use redeem |
| Tokens | `McEmcomm.OAuth.Tokens` / `Token` | Issue, verify, refresh, revoke |
| Scopes | `McEmcomm.OAuth.Scopes` | Three scopes intersected with the live role |
| PKCE | `McEmcomm.OAuth.PKCE` | S256 only |

Routing (`lib/mc_emcomm_web/router.ex`) splits the server into two halves:

- The JSON endpoints go through the `:mcp_api` pipeline: `MCPCors` and an IP-keyed `MCPRateLimit`. There is no browser session and no CSRF. The connector is always on; there is no switch that disables these routes. The routes are `GET /.well-known/oauth-protected-resource` (also at `/mcp`), `GET /.well-known/oauth-authorization-server`, `POST /oauth/register`, `POST /oauth/token`, `POST /oauth/revoke`, and `OPTIONS` preflights for each.
- The consent screen sits in the normal `:browser` pipeline behind `:require_authenticated_user`, inside the `:oauth_consent` live session. An anonymous visitor logs in first and is returned with the same query string. CSRF protection is LiveView's own.

## Configuration

Settings come from environment variables read in `config/runtime.exs` and are exposed through accessors on `McEmcomm.OAuth`.

| Setting | Env var | Default |
|---|---|---|
| Token audience and MCP URL | `MC_EMCOMM_MCP_RESOURCE_URL` | Issuer origin plus `/mcp` |
| Issuer | `MC_EMCOMM_OAUTH_ISSUER` | `https://$PHX_HOST` in prod, `http://localhost:4000` elsewhere |
| Access token TTL | `MC_EMCOMM_MCP_ACCESS_TOKEN_TTL` | 900 s |
| Refresh token TTL | `MC_EMCOMM_MCP_REFRESH_TOKEN_TTL` | 2,592,000 s (30 days) |
| Auth code TTL | `MC_EMCOMM_MCP_AUTH_CODE_TTL` | 60 s |
| Rate limit | `MC_EMCOMM_MCP_RATE_LIMIT` | 120 requests per minute |
| Static client | `MC_EMCOMM_MCP_STATIC_CLIENT_ID` / `_SECRET` | Unset |

The redirect URI allowlist and allowed browser origins (Claude's hosted callbacks and origins) are also configured under `:mcp`.

## Discovery documents

`McEmcomm.OAuth` builds both documents and the controller serves them with `Cache-Control: public, max-age=300`.

- The RFC 9728 protected resource metadata names `resource` (the MCP URL), the single authorization server (the issuer), the supported scopes, and `bearer_methods_supported: ["header"]`.
- The RFC 8414 authorization server metadata advertises the `/oauth/authorize`, `/oauth/token`, `/oauth/register`, and `/oauth/revoke` endpoints. It supports only `response_types: ["code"]` and `response_modes: ["query"]`, grant types `authorization_code` and `refresh_token`, and `code_challenge_methods_supported: ["S256"]`. Token and revocation endpoint auth methods are `none`, `client_secret_post`, and `client_secret_basic`. It also sets `authorization_response_iss_parameter_supported: true`, and the redirects carry `iss` (RFC 9207), and `client_id_metadata_document_supported: true`.

`MCPAuth` (see [MCP Connector](mcp-connector.md)) points unauthenticated callers at the protected resource metadata URL through the `resource_metadata` parameter of its `WWW-Authenticate` challenge, which is how clients find this server.

## Client registration and authentication

`POST /oauth/register` (RFC 7591) calls `Clients.register/1`, which drops any client-supplied `client_id` and `client_secret`.

- Defaults are `client_secret_basic`, grant types `authorization_code` and `refresh_token`, and response type `code`.
- `Client.registration_changeset/2` requires 1 to 10 `redirect_uris`, each passing `OAuth.allowed_redirect_uri?/1`. It limits `client_name` to 160 characters, restricts grant and response types to the supported values, and restricts `application_type` to `web` or `native`.
- The server generates the `client_id` as a random secret. For confidential clients it also generates a 32-byte secret, returned once in the 201 response (`client_secret_expires_at: 0`) and stored only as a SHA-256 digest. Public clients (`token_endpoint_auth_method: "none"`) get no secret.
- Redirect URI errors map to `invalid_redirect_uri`. Other validation errors map to `invalid_client_metadata`.

A **static client** can be configured from the environment for Claude's "Advanced settings" path. It has no database row (`id: nil`), is checked before the table in `Clients.fetch/1`, uses `client_secret_post` when a secret is configured (otherwise `none`), and may be sent to anything the registration allowlist accepts.

A **metadata document client** needs no registration and no row: its `client_id` is the `https` URL of a JSON document describing it (`ClientMetadata`, SPEC.md §28).

- **URL:** `https` on port 443, a host name rather than an address, a path other than `/` without dot segments, no userinfo, query or fragment, at most 255 bytes.
- **Document:** its `client_id` equals the URL exactly, it has a `client_name` of at most 160 characters, it is public (`none` or no auth method, no `client_secret`), and at least one of its `redirect_uris` passes the allowlist below. Others it lists are ignored.
- **When it is read:** only by the consent screen, through `Clients.resolve/1`, on every view and with no cache, at most 20 times a minute per account. `Clients.fetch/1`, which the token and revocation endpoints use, makes no request: it takes such a `client_id` as a public client, and the code or token presented is bound to the URL.
- **How it is fetched:** `ClientMetadata.HTTP` refuses a host with any address that is not public unicast, and connects to the address it checked. [Security Hardening](../concepts/security-hardening.md) lists the limits.

`authenticate_client` in the controller accepts HTTP Basic credentials first, then `client_id` / `client_secret` form fields. `Clients.authenticate/2` requires that a public client present no secret and that a confidential client present the matching one, compared with `Plug.Crypto.secure_compare` on the digests. Any failure is a **401 `invalid_client`**, always 401, so a Claude connection whose dynamic client has disappeared re-registers instead of retrying forever.

## Redirect URI and origin policy

- **Registrable URIs:** one of the configured exact-match URIs, or any `http` loopback URI (`127.0.0.1`, `localhost`, `::1`) on any port and path (RFC 8252 §7.3). Fragments are never allowed.
- **Matching at authorize time:** exact string equality, except that a registered loopback URI matches a presented loopback URI with a different port, provided host, path, and query are identical. This supports the ephemeral-port callbacks of native clients.
- **Browser origins:** `OAuth.allowed_origin?/1` accepts the app's own origin, the issuer and resource origins, the configured allowed origins, and any loopback origin with no path (the MCP Inspector runs in a browser on a local port). The CORS plug uses it.

## Authorization request and consent

`AuthorizationRequest.validate/1` runs in the LiveView `mount/3` before anything renders. Failures fall into two classes, following OAuth 2.1 §4.1.2.1:

1. **Fatal** (`:invalid_client`, `:invalid_client_metadata`, `:invalid_redirect_uri`, or `:rate_limited` when an account has had too many metadata documents read). The user sees "Authorization request refused" and is never redirected to an unverified address.
2. **Redirectable.** The browser is redirected to the already-verified redirect URI with `error`, `error_description`, `state`, and `iss`. The checks are `response_type=code`, `code_challenge_method=S256`, a well-formed 43-character URL-safe challenge, and `resource` equal to `OAuth.resource_url()` exactly (otherwise `invalid_target`). Unknown scopes give `invalid_scope`.

PKCE enforcement is strict in both directions. `PKCE.valid_method?/1` accepts only `S256` (the comments note that `plain` would let anyone who saw the request redeem the code). `PKCE.verify/2` also requires the verifier to match `^[A-Za-z0-9\-._~]{43,128}$` and compares the challenge in constant time.

```mermaid
sequenceDiagram
    participant C as MCP client
    participant B as Browser
    participant L as Consent LiveView
    participant T as Token endpoint
    C->>B: open /oauth/authorize with PKCE S256 and resource
    B->>L: GET (login first if anonymous)
    L->>L: validate request, intersect scopes with live role
    L-->>B: consent page (granted and withheld scopes)
    B->>L: approve
    L->>L: issue single-use code (hashed)
    L-->>B: redirect to redirect_uri with code, state, iss
    B->>C: callback with code
    C->>T: POST /oauth/token with code, code_verifier, resource
    T-->>C: access token and refresh token (no-store)
```

Caption: authorization code flow with PKCE from the consent screen through code redemption at the token endpoint.

The consent page shows the client name (falling back to "an application"), the host that publishes a metadata document client (`#consent-client-host`, because the name is whatever the document says), the signed-in user's email, the scopes that will be granted with their descriptions, and any withheld scopes (labelled "administrators only" or "approved members only"). It also shows the host the browser will be sent to, with an extra warning when the redirect is loopback. A pending member can approve a request that includes `emcomm:member` or names no scopes, and sees a `#consent-pending` notice that until an administrator approves them the application can only view and edit their own profile. If the granted set is empty, as it always is for a rejected or inactive member or a user with no profile, the page shows `#consent-no-access` and offers only Deny. An `approve` event with an empty grant is treated as a denial.

On approve, the LiveView calls `AuthorizationCodes.issue/2`. Every field of the code (user, client, redirect URI, PKCE challenge, resource, granted scopes) comes from the validated request and the live session, never from client-submitted event params. The browser is redirected with `code`, `state`, and `iss`. Deny redirects with `access_denied`. Both paths emit telemetry on `[:mc_emcomm, :mcp, :oauth]` with `operation: :authorize`.

## Scopes and role intersection

Three scopes exist: `emcomm:member`, `emcomm:operations`, and `emcomm:membership`. A scope names an area of the API. The user's tier decides whether they may hold it (see [Permissions and Tiers](../concepts/permissions-and-tiers.md)). `Scopes.permitted_for/1` returns:

- all three scopes for an admin
- `member` and `operations` for an approved member
- `member` only for a pending member, for their own profile
- nothing for rejected or inactive members, and for users with no profile

`Scopes.effective/2` filters the requested set (in canonical order) by the permitted set. An empty request means everything the role permits. The intersection is applied at consent time and again on every refresh, using the user's live role. A downgrade therefore narrows existing grants at the next rotation. If it leaves no scopes, the whole token family is revoked. The `/mcp` `tools/call` path additionally re-checks the live role, as noted in the `Scopes` moduledoc. That check, not the scope, is what limits a pending member's token to the tools for their own profile. `Scopes.parse/1` treats a blank `scope` as "no preference" and rejects unknown scope names.

## Authorization code lifecycle

- **Issue:** a 32-byte URL-safe random secret is returned raw once. Only its SHA-256 is stored, with an expiry of `auth_code_ttl` (60 s by default).
- **Redeem:** `AuthorizationCodes.redeem/2` runs one transaction that does a `SELECT ... FOR UPDATE` on the hashed code, so concurrent token requests cannot both succeed. The code must exist, be unused, be unexpired, belong to the authenticating client, match the `redirect_uri` exactly (the exact-string comparison happens here, after the loopback-port flexibility at authorize time), pass PKCE, and, when `resource` is supplied, match the one it was issued for. On success it is stamped `used_at`.
- **Failure:** every failure rolls back to the same `{:error, :invalid_grant}`, without revealing which check failed. The controller returns 400 `invalid_grant`.

## Token lifecycle

Tokens are opaque (not JWTs). `Tokens.issue/5` inserts an access token and a refresh token in one transaction. They share a `family_id`, client, user, scopes, and audience. Only SHA-256 digests are stored (`hashed_token` is redacted), and raw values are returned once and never logged. Defaults are 15 minutes for access tokens and 30 days for refresh tokens. The token response carries `Cache-Control: no-store` and `Pragma: no-cache`.

- **Verification:** `Tokens.verify_access/2` looks up by digest. The token must be of kind `access`, not revoked, unexpired, and have an audience equal byte for byte to `MC_EMCOMM_MCP_RESOURCE_URL`. `MCPAuth` calls it for every `/mcp` request.
- **Refresh rotation:** the presented refresh token must belong to the authenticating client and be unrevoked and unexpired. It is then revoked, and a new access/refresh pair is issued in the same family with scopes re-intersected against the live role.
- **Reuse detection:** presenting a refresh token that is already revoked (that is, already rotated) is treated as theft. `revoke_family/1` revokes every token in the family and the grant fails with `invalid_grant`. A refresh token that is merely expired, unknown, or owned by another client fails without family revocation.
- **Concurrency:** refresh and revocation first lock every token of the family, in id order (`lock_family/1`), and then read the presented token again. A token presented twice at once is therefore answered as reuse, and a pair being issued while the family is revoked is revoked too. A refused grant is returned as a value, not a rollback, so that the family revocation commits. `state_race_test.exs` covers both.
- **Revocation (RFC 7009):** `POST /oauth/revoke` requires client authentication. Revoking a refresh token revokes its whole family, while an access token is revoked alone. Unknown tokens and tokens owned by other clients are ignored, and the endpoint answers 200 with `{}` either way.
- **Revoking a whole user:** `Tokens.revoke_user/1` revokes every live token one user holds, for all clients. It finds the families that still have a live token and calls `revoke_family/1` on each, so it takes the same lock as refresh and also catches a pair being issued meanwhile. It returns the number of families, one per connected client. No route calls it; operators reach it through `McEmcomm.Release.revoke_connector_tokens/1`.

```mermaid
stateDiagram-v2
    [*] --> Active: issued with family id
    Active --> Rotated: refresh presented, new pair in same family
    Active --> Expired: TTL elapsed
    Active --> Revoked: revoke endpoint
    Rotated --> FamilyRevoked: rotated token presented again
    Active --> FamilyRevoked: live role permits no scopes at refresh
```

Caption: refresh token states. Reuse of a rotated token or loss of all permitted scopes revokes the entire family.

## Token endpoint behavior

`OAuthController.token/2` authenticates the client, then dispatches on `grant_type`. `authorization_code` redeems the code, then issues tokens bound to the code's scopes and resource. `refresh_token` calls `Tokens.refresh/2`. Any other string gives `unsupported_grant_type`, and a missing one gives `invalid_request`. All errors are JSON `{error, error_description}` with `no-store`. Each operation emits `[:mc_emcomm, :mcp, :oauth]` telemetry with its operation (`:register`, `:token`, `:refresh`, `:revoke`) and outcome.

## Operations notes

- **Expired rows are purged hourly.** `McEmcomm.RetentionScrubber` calls `AuthorizationCodes.purge_expired/0` and `Tokens.purge_expired/0`, which delete rows that expired more than a day ago, whether or not they were used or revoked. Correctness does not depend on purging, because verification and redemption check expiry and revocation themselves. One effect follows from it: a rotated refresh token presented after its row is gone is refused like any unknown token and no longer revokes its family. See [Privacy and Retention](../operations/privacy-and-retention.md).
- **Hashed storage:** client secrets, codes, and tokens are stored as SHA-256 digests (`OAuth.hash/1`), and the raw secret is shown once. Secrets are 256-bit random values, so unsalted fast hashing is the chosen design.
- **Rate limiting:** the OAuth endpoints are limited per IP. `/mcp` is additionally limited per token.
- **Clients and tokens are not tied to browser sessions.** Revoking access means revoking the token family or changing the user's role (which takes effect at the next refresh and on each tool call).
- **Operator revocation.** `McEmcomm.Release.revoke_connector_tokens/1` takes an email address, revokes that user's connections and nobody else's, prints how many there were, and returns `{:ok, user}` or `{:error, :not_found}`. It signs the member's clients out but does not keep them out, because they can reconnect through the consent screen; deactivating the membership does. The `stage-accounts` skill runs it on stage and also has the expression that revokes everyone's tokens (see [Agent Skills](../workflows/agent-skills.md)).

## Tests

Focused ExUnit coverage lives in `test/mc_emcomm/oauth/` (`authorization_codes_test`, `clients_test`, `pkce_test`, `scopes_test`, `tokens_test`), `test/mc_emcomm_web/controllers/oauth_controller_test.exs`, and `test/mc_emcomm_web/live/oauth_live/consent_test.exs`. Shared helpers are in `test/support/fixtures/oauth_fixtures.ex`.

## Safe-change notes

- Keep the fatal versus redirectable split in `AuthorizationRequest`. Redirecting on an unverified client or URI would create an open redirect.
- Any new scope must be added to `Scopes.@all`, given a description, and mapped in `permitted_for/1`. The discovery documents and consent screen read from `Scopes.all/0`.
- Keep `invalid_client` as a 401 and keep the single-transaction, locked redemption. Both are deliberate.
- Changing the issuer or `MC_EMCOMM_MCP_RESOURCE_URL` invalidates existing access tokens, because the audience is compared exactly.
