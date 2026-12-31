---
type: concept
title: Security Hardening and Invariants
description: Cross-cutting security rules of the Phoenix app - per-request nonce CSP, no-store caching, Secure/SameSite cookies, mass-assignment and event-param narrowing, auth and 2FA invariants, manual Svix webhook verification, secrets handling, and CI supply-chain audits (Sobelow, mix audit).
tags: [security, csp, csrf, cookies, webhooks, sobelow, supply-chain, invariants]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-31T20:05:15.603Z
sources:
  - id: openwiki-source-92bbb210272340ef4bcd4e16
    resource: repo://.claude/skills/rotate-stage-secrets/scripts/rotate.sh
  - id: openwiki-source-6cad4b8eed1eda2e4658d2d0
    resource: repo://.credo.exs
  - id: openwiki-source-595f351b5cb319ba176d5a86
    resource: repo://.sobelow-conf
  - id: openwiki-source-0bab16f7cc3ad7df249549d6
    resource: repo://config/config.exs
  - id: openwiki-source-c13bf2ea2bdf4091e10f3e07
    resource: repo://config/prod.exs
  - id: openwiki-source-623d21656e31ebf3d3869697
    resource: repo://config/runtime.exs
  - id: openwiki-source-f317ee207e1653d2033c81a4
    resource: repo://CONTRIBUTING.md
  - id: openwiki-source-2f8a875800aaff407efad163
    resource: repo://credo/user_email_lookup.ex
  - id: openwiki-source-284e686492738056ea4790fc
    resource: repo://lib/mc_emcomm_web/client_ip.ex
  - id: openwiki-source-c61de00df69b9aecaee7714e
    resource: repo://lib/mc_emcomm_web/controllers/user_session_controller.ex
  - id: openwiki-source-dd8f2a5b6db98b770fc0a0b9
    resource: repo://lib/mc_emcomm_web/controllers/webhook_controller.ex
  - id: openwiki-source-35e7648cdfb7262dbe3eb892
    resource: repo://lib/mc_emcomm_web/endpoint.ex
  - id: openwiki-source-c9827791916554caceac2b93
    resource: repo://lib/mc_emcomm_web/live/app_live/profile.ex
  - id: openwiki-source-a2f2d896f3d61c0e2c8413e4
    resource: repo://lib/mc_emcomm_web/live/param_helpers.ex
  - id: openwiki-source-261217f2975e148683a53ed5
    resource: repo://lib/mc_emcomm_web/live/user_live/two_factor.ex
  - id: openwiki-source-291e64a593dcc1d316bf823a
    resource: repo://lib/mc_emcomm_web/member_auth.ex
  - id: openwiki-source-be986e8f8e2a129d00d57f1d
    resource: repo://lib/mc_emcomm_web/plugs/cache_raw_body.ex
  - id: openwiki-source-abcd2dbcc077255d582ffb87
    resource: repo://lib/mc_emcomm_web/plugs/content_security_policy.ex
  - id: openwiki-source-67afb5ab36621375b4149af7
    resource: repo://lib/mc_emcomm_web/plugs/mcp_rate_limit.ex
  - id: openwiki-source-787fce8939160df205e10e29
    resource: repo://lib/mc_emcomm_web/plugs/record_sighting.ex
  - id: openwiki-source-e1522e7f5c0f152963846091
    resource: repo://lib/mc_emcomm_web/plugs/verify_resend_signature.ex
  - id: openwiki-source-c440261b7012131fce595b92
    resource: repo://lib/mc_emcomm_web/router.ex
  - id: openwiki-source-c29de7890a9b5fbf025b0ac4
    resource: repo://lib/mc_emcomm_web/user_auth.ex
  - id: openwiki-source-1502ae130f926567dea71dbd
    resource: repo://lib/mc_emcomm/oauth/client_metadata/address.ex
  - id: openwiki-source-25f42e13281012b464052142
    resource: repo://lib/mc_emcomm/oauth/client_metadata/http.ex
  - id: openwiki-source-ed000add9b11fc12a00da059
    resource: repo://lib/mc_emcomm/sightings.ex
  - id: openwiki-source-9b18d8cf170ebb0edfb9d94f
    resource: repo://lib/mc_emcomm/sightings/sighting.ex
  - id: openwiki-source-19fbc20699a8fb92055ed928
    resource: repo://mix.exs
  - id: openwiki-source-c193d40a6466211099cf8338
    resource: repo://SPEC.md
  - id: openwiki-source-3b3c66e629dfe5ebc8b89db5
    resource: repo://test/config/runtime_config_test.exs
  - id: openwiki-source-fdcd98b7bf333b61a42c0e65
    resource: repo://test/mc_emcomm_web/cache_control_test.exs
  - id: openwiki-source-85324b57f72b42dbe9809e6e
    resource: repo://test/mc_emcomm_web/client_ip_test.exs
  - id: openwiki-source-d968407bafd60b03233b2feb
    resource: repo://test/mc_emcomm_web/plugs/content_security_policy_test.exs
  - id: openwiki-source-95033c4389f7f9e1917b79de
    resource: repo://test/project/dependencies_test.exs
generated: { by: "claude-code", at: "2026-12-31T20:05:15.603Z" }
---

# Security Hardening and Invariants

This page collects the security rules that cut across the web layer, accounts, webhooks, the MCP connector and CI. Most are enforced in a few small modules, and the conventions around them are Credo checks and contract tests (see [Project Checks](../testing/project-checks.md)). `SPEC.md` §24 holds the policy; `AGENTS.md` says that a request does not override a MUST in `SPEC.md`. See also [Membership and Accounts](membership-and-accounts.md), [Permissions and Tiers](permissions-and-tiers.md), [MCP Connector](../integrations/mcp-connector.md) and [Resend Email and Webhooks](../integrations/resend-email-and-webhooks.md).

## Browser pipeline: CSP, headers, caching

All HTML routes go through the router's `:browser` pipeline, in this order: `protect_from_forgery`, `put_secure_browser_headers`, `McEmcommWeb.Plugs.ContentSecurityPolicy`, `put_no_store_cache_control`, then `fetch_current_scope_for_user` (`lib/mc_emcomm_web/router.ex`).

### Content-Security-Policy with a per-request nonce

`McEmcommWeb.Plugs.ContentSecurityPolicy` generates 16 random bytes per request, base64-encodes them, assigns them as `@csp_nonce` (used by the root layout's inline scripts and by LiveDashboard) and emits the `content-security-policy` header.

- `script-src` is `'self' 'nonce-…'` only, with no `'unsafe-inline'`: injected markup carries no nonce and cannot execute.
- `style-src` deliberately keeps `'unsafe-inline'` because Leaflet and LiveDashboard write style attributes; the plug documents this as a conscious trade-off (CSS injection is a weaker vector, and tightening it would break maps).
- Locked-down directives: `default-src 'self'`, `base-uri 'self'`, `object-src 'none'`, `frame-ancestors 'self'`, `form-action 'self'`, `font-src 'self' data:`.
- `frame-src` allows `'self'` (dev LiveReloader) and `https://calendar.google.com` (the Calendar page).
- The policy is built **per request**, not at compile time, because two origins come from runtime config: the OSM tile endpoint (`:map_tile_url`, `img-src`) and the S3 storage endpoint (`:storage_url`, DigitalOcean Spaces on stage, which goes in `img-src` for presigned images and `connect-src` for browser XHR uploads). Only scheme, host and non-default port are emitted (the `{z}/{x}/{y}` template is stripped). An unset or non-absolute URL is omitted, so `connect-src` is `'self'` only in test and in dev without `AWS_ENDPOINT_URL_S3`; `mix dev.server` defaults that variable to S3Mock, whose origin is then allowed.
- LiveDashboard is pointed at the same nonce via `csp_nonce_assign_key` in the router.

The dev-only `:dev_browser` pipeline (Swoosh mailbox preview) intentionally has no CSP because third-party inline scripts cannot carry the nonce; it is compiled only when `:dev_routes` is set.

Tests (`test/mc_emcomm_web/plugs/content_security_policy_test.exs`) assert nonce-only scripts, a fresh nonce per request, the locked-down directives, that the tile origin is a bare origin, and that the storage origin appears in `img-src`/`connect-src` only when configured. That test file is synchronous because it rewrites `:storage_url`.

### `Cache-Control: no-store`

Every `:browser` response is sent with `cache-control: no-store`. Pages carry a per-request nonce, a CSRF token and the session cookie, so a shared cache would reuse nonces across users and leak tokens. `test/mc_emcomm_web/cache_control_test.exs` checks both a controller page (`/`) and a public LiveView (`/about`) return exactly `["no-store"]`. The sighting pipeline additionally sets `x-robots-tag: noindex, nofollow` and requires login before anything is recorded, so a crawler can never create a sighting and every sighting names the account that made it.

### Cookies and transports

- The session cookie (`_mc_emcomm_key`, signed, `SameSite=Lax`) and the signed remember-me cookie (14 days, `SameSite=Lax`) are marked `Secure` through the compile-time `:secure_cookies` flag: `false` in `config/config.exs`, `true` in `config/prod.exs`. Dev and test run on plain HTTP, where browsers would drop Secure cookies (`lib/mc_emcomm_web/endpoint.ex`, `lib/mc_emcomm_web/user_auth.ex`).
- LiveView long polling is disabled (`longpoll: false`) as defense in depth against CVE-2026-32689; WebSockets are the only LiveView transport.

## Route classes and CSRF

Only routes in `:browser` carry CSRF protection. Deliberately sessionless routes are authenticated differently:

| Route | Authentication |
| --- | --- |
| `POST /webhooks/resend` | Svix HMAC signature (`VerifyResendSignature`) |
| `POST /mcp` | Bearer token (`MCPAuth`) plus per-token rate limiter |
| `/oauth/register`, `/oauth/token`, `/oauth/revoke`, `.well-known` documents | Client credentials / public metadata, in `:mcp_api` (CORS, per-IP rate limit; always on) |
| `/healthz/*`, `/robots.txt`, `/sitemap.xml` | Public, no session |

The only browser-session part of the OAuth server is the consent screen `/oauth/authorize`, which uses `:browser` and requires login. LiveDashboard (`/dev/dashboard`) sits behind `:require_authenticated_user` **and** `:require_admin_user` in every environment, because it exposes process state, ETS and the application environment (Resend key, webhook secret, database URL) and registration is open to the public.

## Input narrowing

### Mass assignment

Fields set programmatically (for example `user_id`) must **not** be listed in `cast/3`; set them explicitly when building the struct. The Credo check `McEmcomm.Credo.CastProgrammaticField` (`MC0003`) refuses a `belongs_to` key or a privilege or credential column in `cast/3`; the older schemas that still do it are listed in `.credo.exs`, and that list only shrinks. The sighting schema is the worked example: `user_id` is set on the struct by `Sightings.record_visit/2` and never cast, `Sightings.submit/3` keeps only `note` and `claimed_responsibility` from the submitted params before adding the `member_id` it resolved itself, the operation link is set by `Sighting.match_changeset/3` with `change/2`, and `verified` is never cast. Nothing in the application writes `verified`, on sightings or on member courses and certifications (`lib/mc_emcomm/sightings/sighting.ex`, `lib/mc_emcomm/sightings.ex`).

### LiveView event params

`McEmcommWeb.ParamHelpers` treats client-shaped event payloads as untrusted:

- `id/1` returns an integer, or `nil` when the param is not wholly an integer (`Integer.parse` with an empty remainder) or does not fit a `bigint` id. This avoids `String.to_integer/1`, or Postgrex on a number too wide, raising and crashing the LiveView process.
- `known_id/2` additionally requires that the id be present in a list of records the socket rendered, so the handler can decline ids the page never offered.

Admin member/operation/position pages, the directory pagination, the member and public operation pages, the net page and user settings use `id/1`; the member operation page's attendance form also uses `known_id/2` over its approved-member list; `AppLive.Profile` uses `known_id/2` for capabilities, courses and certifications. That narrowing is what bounds the per-record upload names (`:"course_evidence_#{id}"`) to the catalog rather than to attacker-controlled atom creation, which is the reason Sobelow's `DOS.BinToAtom` finding is acknowledged. New event handlers that take ids should go through these helpers; a new interpolated atom without such narrowing is a regression.

## Authentication invariants

These are the rules not to weaken (`SPEC.md` §24, §27 and §29):

- Magic-link and password login are both first-class; **login is required at confirmation** as a pre-stuffing defense.
- Two-factor (TOTP, optional per user): the secret is `users.totp_secret` (redacted); recovery codes are SHA-256 hashed and single-use, and a TOTP code is spent once even by two simultaneous logins (the user's row is locked). Login-challenge codes are verified and sessions minted **only** in `UserSessionController.verify_two_factor/2`; the one code a LiveView checks is the enrollment confirmation (`UserLive.TwoFactor`, via `Accounts.enable_totp/3`). The parked login in the session (`:pending_two_factor`) holds no secrets, expires after 10 minutes and after 5 wrong codes (`UserAuth`). Wrong authenticator codes are also counted per account and login method in the database: the fifth locks that method, for 15 minutes at first and up to a day, while the other method and recovery codes keep working (see [Membership and Accounts](membership-and-accounts.md)). Operator reset is `McEmcomm.Release.disable_totp/1`.
- Multiple emails: look users up with `Accounts.get_user_by_email/1`, never `Repo.get_by(User, email: …)`, which the Credo check `McEmcomm.Credo.UserEmailLookup` (`MC0002`) refuses. When claiming an address another account holds, that account is merged (`McEmcomm.AccountMerge`). Do not weaken: the emailed link works only from the session of the requesting account; the add-email form answers identically whether or not the address is taken; and an account with 2FA enabled is never absorbed.
- One address, one account: whoever stores an address takes a lock on it and checks the other table first (`Accounts.EmailClaim`).
- A pending member can reach only their own profile: the `:profile` live session on the web, and the own-profile tools under `emcomm:member` over MCP.
- Authorization: a member or admin page that is already open is checked again before every event (`MemberAuth`), members-only resources are hidden from anonymous visitors, and MCP tools re-check `McEmcomm.Accounts.Scope` on every call (see [Permissions and Tiers](permissions-and-tiers.md)).

## MCP and OAuth secrets

The MCP server and OAuth 2.1 server are hand-rolled; do not add an MCP/OAuth framework (`test/project/dependencies_test.exs` refuses the known ones). Never log or return a token, authorization code, client secret or PKCE verifier; these are stored SHA-256-hashed only. The raw session token (`users_tokens.token`) and a sighting's `session_token` are stored as they are and are `redact: true`, so `inspect` and crash reports do not print them; `schema_contract_test.exs` fails for a credential field that is not redacted. The server speaks only MCP revision 2026-07-28 (stateless; no legacy fallback). See [MCP Connector](../integrations/mcp-connector.md).

A client ID metadata document is the one URL a client can have the server fetch. `OAuth.ClientMetadata.HTTP` guards against server-side request forgery: it resolves the host itself, refuses it if any address is not public unicast (`ClientMetadata.Address`), connects to the address it checked with TLS verified against the host name, follows no redirect, takes only JSON of at most 5 KB, and gives the whole exchange five seconds. Only the consent screen reads documents, at most 20 a minute per account. See [OAuth Authorization Server](../integrations/oauth-authorization-server.md).

## Manual webhook signature verification

`McEmcommWeb.Plugs.VerifyResendSignature` implements the Svix scheme without a `svix` dependency (a deliberate decision: do not add one).

```mermaid
flowchart LR
  A[POST /webhooks/resend] --> B[CacheRawBody keeps raw chunks]
  B --> C{svix-id, timestamp, signature present?}
  C -- no --> X[401 invalid signature, halt]
  C -- yes --> D{timestamp within 300s?}
  D -- no --> X
  D -- yes --> E{HMAC-SHA256 id.ts.body matches a v1 signature?}
  E -- no --> X
  E -- yes --> F[WebhookController: dedupe on svix-id, 200, async handle_event]
```

- `CacheRawBody` (a `Plug.Parsers` `body_reader`) stores raw chunks only for paths under `/webhooks`, accumulating across `{:more, …}` reads.
- The key is `RESEND_WEBHOOK_SECRET` (`:resend_webhook_secret`) with the `whsec_` prefix stripped and base64-decoded; the signed string is `"#{id}.#{timestamp}.#{raw body}"`.
- The signature header can hold several space-separated values; only `v1,`-tagged ones count, and any constant-time (`Plug.Crypto.secure_compare/2`) match passes. Other schemes are ignored, not treated as bare v1.
- Missing or duplicate headers, non-integer timestamps, stale/future timestamps (±300 s) and mismatches all yield a uniform `401` and halt.
- After verification, `WebhookController` records the `svix-id` for dedupe (duplicates still get 200), then handles the event in a supervised task. Only the id and type are persisted; email metadata is not stored.

## Client IP resolution

`McEmcommWeb.ClientIP.from_conn/2` is the single place a visitor's address is derived. It feeds the sightings record (`RecordSighting`, with `forwarded_for?: true`) and the IP-keyed MCP/OAuth rate limiter (`MCPRateLimit`, default options). The order is:

1. `CF-Connecting-IP`, but only when the socket peer is loopback (`127.0.0.0/8` or `::1`, see `ClientIP.loopback?/1`). On the stage host the Cloudflare Tunnel daemon (`cloudflared`) connects to the app over localhost, so a remote client, whose peer address is never loopback, cannot spoof this header.
2. The first `X-Forwarded-For` address, only when the caller passes `forwarded_for?: true`. The rate limiter does not, so a client cannot choose its own rate-limit bucket with that header.
3. The socket peer (`conn.remote_ip`).

There is no `Fly-Client-IP` step: the app no longer runs on Fly.io, and a header any peer could set would let a client choose its own address.

Blank header values fall through to the next source. `test/mc_emcomm_web/client_ip_test.exs` pins each step, including that a remote peer's `CF-Connecting-IP` is ignored. Do not trust a new proxy header without the same peer check.

## Secrets and configuration

The production database connection uses verified TLS: with `DATABASE_CA_CERT_FILE` set, `config/runtime.exs` configures the Repo with `verify: :verify_peer` against that CA, SNI and HTTPS-style host-name matching on the `DATABASE_URL` host; `DATABASE_SSL=true` verifies against the OS trust store instead; with neither, the connection is plain TCP (a local PostgreSQL). `?sslmode=` in the URL is ignored by Ecto, so it is not a way to turn TLS on.

Never commit secrets. Production secrets are read from environment variables in `config/runtime.exs`; `CONTRIBUTING.md § Deployment` lists them. Stage credentials are rotated with the `rotate-stage-secrets` skill, whose script passes values through pipes and SSH stdin so that none reaches a terminal, an argument, or a transcript (see [Agent Skills](../workflows/agent-skills.md)). Only `config/dev.exs` and `config/test.exs` hold the generated `secret_key_base`, and Sobelow ignores exactly those two files.

## Supply-chain and static analysis in CI

- `mix audit` runs `hex.audit` (retired packages) and `deps.audit` (advisories, via `mix_audit`). No advisory is acknowledged: the gun acknowledgement left with the dev-only Sprites SDK, and the hackney advisories left with `ua_inspector`. If one must be acknowledged, the `audit` alias in `mix.exs` gains `--ignore-advisory-ids GHSA-...` with a reviewed justification beside it.
- `mix sobelow --config` uses `.sobelow-conf` with `exit: "low"`, so any unreviewed finding fails the build. Reviewed, accepted findings:
  - `Config.CSP`: the policy is sent by the dedicated plug (needs nonce and runtime origins), and the plug's test asserts more than the check would.
  - `DOS.BinToAtom`: per-record upload atoms in `AppLive.Profile`, bounded by `known_id/2`.
  - `Config.CSRFRoute`: the Resend webhook and the MCP/OAuth POST routes, authenticated by signature, bearer token or client credentials.
  - `XSS.Raw`: `raw/1` is used only for QR SVGs that EQRCode builds from server-side strings (`AdminLive.InventoryIndex.qr_svg/1`, `UserLive.TwoFactor.qr_svg/1`).
- The ignore list is kept in `.sobelow-conf` rather than `@sobelow_skip` attributes because unused module attributes are compiler warnings and CI compiles with `--warnings-as-errors`. Revisit the entries when the app gains a new `raw/1`, a route outside `:protect_from_forgery`, a secret in configuration, or another interpolated atom.
- Both audits and Sobelow run in CI and in `mix prepush`, not in the `mix precommit` subset.

## Do-not-weaken checklist

Where a check exists it is named; the rest is `SPEC.md` policy.

1. Never commit secrets; configuration comes from env vars via `config/runtime.exs`.
2. Keep login required at magic-link confirmation (pre-stuffing defense).
3. Keep webhook signature verification manual; do not add `svix` (`dependencies_test.exs`).
4. Never put programmatically set fields (e.g. `user_id`) in `cast/3` (`MC0003`).
5. Verify TOTP codes and mint 2FA sessions only in `UserSessionController.verify_two_factor/2`; keep recovery codes hashed and single-use; keep `:pending_two_factor` free of secrets; keep the per-account lock apart for each login method, with recovery codes outside it.
6. Look users up via `Accounts.get_user_by_email/1` (`MC0002`); keep the email-claim link session-bound, the add-email response enumeration-safe, and never absorb a 2FA-enabled account.
7. Do not add an MCP/OAuth framework or a legacy MCP fallback; never log or return tokens, codes, client secrets or PKCE verifiers (stored SHA-256-hashed only); tools re-check `Accounts.Scope` and do not query the database themselves (`MC0001`). Never add a setting that turns the connector off.
8. Keep `/mcp`, `/oauth/{token,register,revoke}` and `.well-known` in `:mcp_api` (sessionless); only the consent screen uses `:browser` (`route_policy_test.exs`).
9. Dependencies must be MIT, Apache-2.0, BSD, ISC or GPL-3.0 compatible GPL, and never AGPL (`dependencies_test.exs`). The project itself is GPL-3.0.
10. Inline scripts in templates carry the CSP nonce or are colocated hooks (`McEmcomm.Credo.InlineScript`, `MC0007`).

The code and tests also fix these invariants: no `'unsafe-inline'` in `script-src`, `no-store` on every browser response, and LiveDashboard behind admin authentication.
