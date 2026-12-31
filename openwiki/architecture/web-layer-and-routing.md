---
type: architecture
title: Web Layer, Router Pipelines and live_sessions
description: How the Phoenix endpoint, router pipelines (browser, mcp_api, mcp_auth, resend_webhook, sighting), live_sessions with on_mount hooks, CSP/no-store plugs, layouts and client JS hooks compose into the request path of McEmcommWeb.
tags: [web, router, pipelines, live_session, on_mount, csp, plugs, layouts, liveview]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-31T20:05:15.603Z
sources:
  - id: openwiki-source-ab078b5237705217b2fcc1d5
    resource: repo://assets/js/app.js
  - id: openwiki-source-150f5a19af236ea23610250b
    resource: repo://assets/js/hooks/index.js
  - id: openwiki-source-7f8fa983a20b0436dbc7c4d8
    resource: repo://assets/js/hooks/sighting_client.js
  - id: openwiki-source-eabb0c8e9eb519517e5c57a6
    resource: repo://lib/mc_emcomm_web/active_net.ex
  - id: openwiki-source-284e686492738056ea4790fc
    resource: repo://lib/mc_emcomm_web/client_ip.ex
  - id: openwiki-source-62c3dcd4dcfe2b963d8527b2
    resource: repo://lib/mc_emcomm_web/components/layouts.ex
  - id: openwiki-source-1a849a585fd2f4f7fbbce26c
    resource: repo://lib/mc_emcomm_web/components/layouts/root.html.heex
  - id: openwiki-source-e66d742fa9d10e75acd69904
    resource: repo://lib/mc_emcomm_web/components/license_sync_components.ex
  - id: openwiki-source-35e7648cdfb7262dbe3eb892
    resource: repo://lib/mc_emcomm_web/endpoint.ex
  - id: openwiki-source-ba3e6289243cb705a2033dae
    resource: repo://lib/mc_emcomm_web/live/admin_live/member_index.ex
  - id: openwiki-source-69480306046e3db56bbb216f
    resource: repo://lib/mc_emcomm_web/live/admin_live/operation_index.ex
  - id: openwiki-source-c9827791916554caceac2b93
    resource: repo://lib/mc_emcomm_web/live/app_live/profile.ex
  - id: openwiki-source-d185a0764aba62fb0c83023b
    resource: repo://lib/mc_emcomm_web/live/member_helpers.ex
  - id: openwiki-source-0f243c1a2a57ae93a8bc63fe
    resource: repo://lib/mc_emcomm_web/live/operation_live/show.ex
  - id: openwiki-source-53790c3b52da7483031fb550
    resource: repo://lib/mc_emcomm_web/live/sighting_live/show.ex
  - id: openwiki-source-7c1502762784f74478b88d46
    resource: repo://lib/mc_emcomm_web/live/user_live/settings.ex
  - id: openwiki-source-291e64a593dcc1d316bf823a
    resource: repo://lib/mc_emcomm_web/member_auth.ex
  - id: openwiki-source-abcd2dbcc077255d582ffb87
    resource: repo://lib/mc_emcomm_web/plugs/content_security_policy.ex
  - id: openwiki-source-969c5bb5892214aa1f98a20e
    resource: repo://lib/mc_emcomm_web/plugs/mcp_auth.ex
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
  - id: openwiki-source-96fbceb5bf2216a96b872a24
    resource: repo://lib/mc_emcomm/accounts/scope.ex
  - id: openwiki-source-543ac4d5daec79e15dfd91c6
    resource: repo://test/mc_emcomm_web/active_net_test.exs
  - id: openwiki-source-fdcd98b7bf333b61a42c0e65
    resource: repo://test/mc_emcomm_web/cache_control_test.exs
  - id: openwiki-source-6dd25bcd89a48e01aa906460
    resource: repo://test/mc_emcomm_web/live_session_auth_test.exs
  - id: openwiki-source-1e58d24aacb4bc9700c42ff0
    resource: repo://test/mc_emcomm_web/plugs/record_sighting_test.exs
generated: { by: "claude-code", at: "2026-12-31T20:05:15.603Z" }
---

# Web Layer, Router Pipelines and live_sessions

`McEmcommWeb` is a Phoenix/LiveView front end with three very different audiences on one router: anonymous public visitors, approved members and admins, and machine clients (the MCP connector, Resend webhooks, health probes). The design keeps each audience on its own **pipeline** (HTTP-level plugs) and, for LiveViews, its own **live_session** (socket-level `on_mount` hooks). Authorization is enforced at both levels because LiveView navigation between sessions costs a full HTTP request, but navigation *within* a session does not re-run plugs.

Main files: [`router.ex`](../../lib/mc_emcomm_web/router.ex), [`endpoint.ex`](../../lib/mc_emcomm_web/endpoint.ex), [`user_auth.ex`](../../lib/mc_emcomm_web/user_auth.ex), [`member_auth.ex`](../../lib/mc_emcomm_web/member_auth.ex), [`active_net.ex`](../../lib/mc_emcomm_web/active_net.ex), `lib/mc_emcomm_web/plugs/`, [`components/layouts.ex`](../../lib/mc_emcomm_web/components/layouts.ex), and `assets/js/`.

Related: [Permissions and tiers](../concepts/permissions-and-tiers.md), [Security hardening](../concepts/security-hardening.md), [Maps and client hooks](maps-and-client-hooks.md), [Adding a LiveView or route](../workflows/adding-a-liveview-or-route.md).

## Request path

```mermaid
flowchart TD
  A["Request"] --> B["Endpoint plugs: Static, RequestId, Telemetry, TraceContext"]
  B --> C["Plug.Parsers with CacheRawBody and MCPBodyParser"]
  C --> D["Session cookie, then Router"]
  D --> E["Pipeline for the matched scope"]
  E --> F["Controller action"]
  E --> G["live_session on_mount hooks"]
  G --> H["LiveView mount, then render in Layouts"]
```

Caption: the shared endpoint stack runs first; the router then selects a pipeline and, for LiveViews, a live_session.

### Endpoint

[`McEmcommWeb.Endpoint`](../../lib/mc_emcomm_web/endpoint.ex) provides:

- **Cookie session** (`_mc_emcomm_key`, signed not encrypted, `SameSite=Lax`). `secure:` follows the compile-time `:secure_cookies` setting, so it is off in dev and test, which run on plain HTTP, and on in prod, which is served over HTTPS.
- **LiveView socket at `/live` with `longpoll: false`.** Long polling is disabled as defence in depth for CVE-2026-32689; WebSockets are the only transport. The socket carries the session in `connect_info`. The client matches this: `assets/js/app.js` deliberately sets no `longPollFallbackMs`, because a fallback would flip phoenix.js onto a transport that 404s and leave the page stuck on "Attempting to reconnect".
- **`Plug.Static`** limited to `McEmcommWeb.static_paths()`.
- **`TraceContext`** and request-id/telemetry plugs.
- **`Plug.Parsers`** with a custom `body_reader` (`CacheRawBody`) that retains the raw body so webhook signatures can be verified later, and `MCPBodyParser`, which accepts `application/json` for `/mcp` only so a malformed JSON-RPC body becomes a JSON-RPC parse error rather than a generic 400.
- Dev-only extras (`Tidewave`, live reload, code reloader) are compiled in conditionally.

The Prometheus listener is separate: [`MetricsEndpoint`](../../lib/mc_emcomm_web/metrics_endpoint.ex) serves only `GET /metrics` via `PromEx.Plug` and 404s otherwise.

## Pipelines

| Pipeline | Plugs (in order) | Purpose |
|---|---|---|
| `:browser` | `accepts html`, `fetch_session`, `fetch_live_flash`, root layout, `protect_from_forgery`, `put_secure_browser_headers`, `ContentSecurityPolicy`, `put_no_store_cache_control`, `fetch_current_scope_for_user` | All HTML pages. Ends by assigning `current_scope` (an `Accounts.Scope`, guest scope when not logged in). |
| `:api` | `accepts json` | Defined for JSON routes; no routes in the current router use it. |
| `:mcp_api` | `MCPCors`, `MCPRateLimit key: :ip` | MCP/OAuth surface: JSON, no session, no CSRF. |
| `:mcp_auth` | `MCPAuth`, `MCPRateLimit key: :token` | Bearer auth for `POST /mcp`, then a per-token limiter. |
| `:resend_webhook` | `accepts json`, `VerifyResendSignature` | Signature-authenticated inbound webhooks. |
| `:sighting` | `put_noindex_header`, `require_authenticated_user`, `RecordSighting` | QR-scan sighting capture behind login (always combined with `:browser`). |
| `:dev_browser` | session, CSRF, secure headers (no CSP) | Dev-only Swoosh mailbox preview; compiled only when `:dev_routes` is set. |

### Browser pipeline: CSP nonce and no-store

- **CSP nonce.** [`ContentSecurityPolicy`](../../lib/mc_emcomm_web/plugs/content_security_policy.ex) generates 16 random bytes per request, assigns them as `@csp_nonce`, and emits a policy assembled per request. `script-src` is `'self'` plus that nonce only (no `'unsafe-inline'`), so injected markup never executes. `style-src` keeps `'unsafe-inline'` because Leaflet and LiveDashboard write style attributes. `default-src 'self'`, `object-src 'none'`, `frame-ancestors 'self'`, `form-action 'self'` and `base-uri 'self'` are fixed. `img-src` adds the OSM tile origin (`:map_tile_url`) and the object-storage origin (`:storage_url`, the DigitalOcean Spaces endpoint); `connect-src` adds the storage origin for direct browser uploads; `frame-src` allows `https://calendar.google.com` for the calendar page. Unset origins are simply omitted; the storage origin is unset in test and in a plain `mix phx.server` without `AWS_ENDPOINT_URL_S3`, while `mix dev.server` defaults it to S3Mock. The root layout carries the nonce on its inline theme script, and LiveDashboard is pointed at the same assign via `csp_nonce_assign_key`.
- **`Cache-Control: no-store`.** `put_no_store_cache_control` is applied to every browser response. Each HTML response embeds a per-request nonce, a CSRF token and a session cookie; a shared cache would replay nonces across users and leak tokens. `cache_control_test.exs` asserts this for both `/` and a public LiveView.
- The dev mailbox preview is intentionally outside this pipeline because third-party HTML carries inline scripts the nonce cannot reach.

### `:sighting`

Update point 0 of the sighting-first QR flow. The page is behind login so every sighting records the account that made it: `require_authenticated_user` sends an anonymous scan to `/users/log-in` with the path stored for the return trip, and nothing is recorded until the visitor comes back logged in. `RecordSighting` then runs on the *disconnected* HTTP request, before the LiveView plug, so a `sightings` row exists even if the WebSocket never connects. It stores `sighting_id` and `sighting_session_token` in the session so both the disconnected and connected mounts of `SightingLive.Show` find the same row. The row carries the logged-in user's id. No row is written for unknown assets or retired (`active: false`) assets, and any earlier sighting is dropped from the session so it cannot be reused for another asset. The pipeline sets `X-Robots-Tag: noindex, nofollow` first, so the header also goes out on the login redirect. There is no user-agent crawler detection: a crawler has no session and never gets past the redirect. The client IP comes from `McEmcommWeb.ClientIP.from_conn(conn, forwarded_for?: true)`: `CF-Connecting-IP` (trusted only when the socket peer is loopback, which is how `cloudflared` reaches the app on the stage host), then the first `X-Forwarded-For` address, then `conn.remote_ip`. There is no `Fly-Client-IP` fallback any more.

### MCP pipelines

The connector is always on: `:mcp_api` has no enable switch. `MCPCors` and an IP-keyed `MCPRateLimit` (429 with `Retry-After`) follow; the IP key is `McEmcommWeb.ClientIP.from_conn/1`, the same resolver the sighting plug uses but without the `X-Forwarded-For` fallback, so a client cannot pick its own rate-limit bucket by sending that header. `MCPAuth` then verifies a hashed bearer token whose audience must equal the configured resource URL, assigns an `McEmcomm.MCP.Context` as `:mcp_context`, and answers 401/403 with a `WWW-Authenticate` challenge that points at protected-resource metadata so clients can discover the OAuth server. Only `POST /mcp` goes through `:mcp_auth`; `GET`/`DELETE`/`OPTIONS /mcp` use `:mcp_api` alone (405 or CORS preflight). The OAuth metadata, `register`, `token` and `revoke` endpoints are also in `:mcp_api`. The consent screen is the single browser-session, CSRF-protected piece (see table).

### Resend webhook

`VerifyResendSignature` implements the Svix scheme without the svix library: `svix-id`, `svix-timestamp` and `svix-signature` headers, HMAC-SHA256 over `id.timestamp.rawbody` using the base64-decoded `whsec_` secret, `v1`-tagged signatures only, constant-time comparison, and a 300-second timestamp tolerance. Any failure yields `401 invalid signature`. It depends on the raw body cached by `CacheRawBody`.

## Route scopes, pipelines and live_sessions

| Route scope | Pipeline(s) | live_session | `on_mount` hooks | Audience |
|---|---|---|---|---|
| `/` (`PageController :home`) | `:browser` | none (controller) | none | Everyone |
| `/about`, `/training`, `/resources`, `/calendar`, `/donations`, `/operations`, `/operations/:id` | `:browser` | `:public` | `UserAuth :mount_current_scope`, `ActiveNet` | Everyone |
| `/a/:public_id/s` | `:browser`, `:sighting` | `:sighting` | `UserAuth :require_authenticated`, `ActiveNet` | Any logged-in account that scans an asset QR code |
| `/app/*` (dashboard, directory, operations and their ICS 205, frequencies, inventory, net console) | `:browser`, `:require_authenticated_user` | `:member` | `MemberAuth :require_member`, `ActiveNet` | Approved members and admins |
| `/app/profile` | `:browser`, `:require_authenticated_user` | `:profile` | `MemberAuth :require_profile`, `ActiveNet` | Pending and approved members, and admins |
| `/admin/*` | `:browser`, `:require_authenticated_user` | `:admin` | `MemberAuth :require_admin`, `ActiveNet` | Admins only |
| `/oauth/authorize` | `:browser`, `:require_authenticated_user` | `:oauth_consent` | `UserAuth :require_authenticated`, `ActiveNet` | Logged-in users consenting to an MCP client |
| `/users/settings*` | `:browser`, `:require_authenticated_user` | `:require_authenticated_user` | `UserAuth :require_authenticated`, `ActiveNet` (plus `UserAuth :require_sudo_mode` declared in `UserLive.Settings` and `UserLive.TwoFactor`) | Any logged-in user; account and two-factor settings need recent authentication |
| `/users/register`, `/users/log-in*`, `/users/two-factor` | `:browser` | `:current_user` | `UserAuth :mount_current_scope`, `ActiveNet` | Visitors and users |
| `POST /users/log-in`, `/users/two-factor`, `DELETE /users/log-out` | `:browser` | none (controller) | none | Visitors and users |
| `POST /users/update-password` | `:browser`, `:require_authenticated_user` | none (controller) | none | Logged-in users |
| `/dev/dashboard` (LiveDashboard) | `:browser`, `:require_authenticated_user`, `require_admin_user` | none (Phoenix.LiveDashboard) | none | Admins only |
| `/dev/mailbox` | `:dev_browser` | none | none | Dev builds only |
| `/robots.txt`, `/sitemap.xml` | none | none | none | Crawlers; generated per request |
| `/healthz/live`, `/ready`, `/version` | none | none | none | Probes; liveness has no dependencies |
| `POST /webhooks/resend` | `:resend_webhook` | none | none | Resend (signature) |
| `/.well-known/oauth-*`, `/oauth/register`, `/oauth/token`, `/oauth/revoke`, non-POST `/mcp` | `:mcp_api` | none | none | MCP/OAuth clients |
| `POST /mcp` | `:mcp_api`, `:mcp_auth` | none | none | MCP clients with a bearer token |

Notes:

- **Defence in two layers.** `require_authenticated_user` rejects anonymous visitors at the HTTP request, storing the GET path in `:user_return_to` so login returns the user there. The `on_mount` hooks repeat the check for navigation over the socket and, for `:member`/`:profile`/`:admin`, add the tier test. Hiding UI links is not the control; the hooks are.
- **Redirect semantics.** `UserAuth :require_authenticated` redirects to `/users/log-in`. `MemberAuth` hooks first run `:require_authenticated`; a logged-in user who fails the tier test is flashed an error and redirected to `/`. `:require_member` accepts `Scope.approved_member?` *or* `Scope.admin?`, so an admin without a member profile can enter `/app`. `:require_profile` accepts `Scope.profile_holder?` (a pending or approved member) or an admin. `live_session_auth_test.exs` has one test per gate.
- **A page left open.** All three `MemberAuth` hooks also attach a `:recheck_tier` hook on `:handle_event`. Before every event it reads the user, profile and positions again (`Scope.refresh/1`) and applies the same tier test, so someone deactivated or demoted while a page is open is flashed the error and redirected instead of having the event handled.
- **Admin actions on member pages.** The `:member` session admits every approved member, so an admin-only event on an `/app` page needs its own check in the handler. `OperationLive.Show` renders the form for recording another member's attendance only for admins, and its `record_attendance` handler also matches on `admin?: true` and refuses anyone else.
- **Route policy test.** `test/mc_emcomm_web/route_policy_test.exs` fails for a route outside `/app` and `/admin` until it is listed there as open, and checks each tier's pipeline, `live_session` and hooks. See [Project Checks](../testing/project-checks.md).
- **LiveDashboard** exposes process state, ETS and the application environment (API key, webhook secret, DB URL), so it needs `require_admin_user` in every environment; registration is open to the public, and LiveView in another live_session always costs a full HTTP request, making this pipeline the only way in.
- **Remember-me and sessions** (in `UserAuth`): a 14-day signed remember-me cookie, session-token reissue after 7 days, session renewal on login, `live_socket_id` broadcasts to disconnect sockets on logout, and a parked `:pending_two_factor` session entry (10-minute window, 5 attempts) between a successful primary factor and the TOTP challenge. Wrong authenticator codes are also counted per account, in the database (see [Membership and Accounts](../concepts/membership-and-accounts.md)). `on_mount :require_sudo_mode` is the re-authentication gate: `UserLive.Settings` and `UserLive.TwoFactor` declare it themselves with `on_mount {McEmcommWeb.UserAuth, :require_sudo_mode}`, in addition to the live_session's hooks. It halts with the flash "You must re-authenticate to access this page." and a redirect to `/users/log-in` unless `Accounts.sudo_mode?(user, -10)` holds. The settings event handlers re-assert `Accounts.sudo_mode?(user)` before sensitive changes.

## The ActiveNet hook

[`McEmcommWeb.ActiveNet`](../../lib/mc_emcomm_web/active_net.ex) is mounted in **every** live_session. On mount it assigns `:active_net` from `Net.latest_active_session()` (the most recent net on the air, or `nil`). When the socket is connected it subscribes to `Net.subscribe_nets/0` and attaches a `:handle_info` hook. On `{:nets_changed, :session_started | :session_ended}` it re-queries and reassigns; other `:nets_changed` reasons (such as `:checkin`, `:aprs_checkin`, `:keyword` and `:operation`) cannot change the flag and are dropped. Two caveats matter when changing it:

- The hook **halts** on every `{:nets_changed, _}` message, so a LiveView that needs those messages itself must attach its own hook *before* this one. Use `ActiveNet.attach_before(socket, name, fun)` rather than a plain `attach_hook/4`: it detaches the `:active_net` `:handle_info` hook, attaches `fun` under `name`, then re-attaches the ActiveNet hook behind it. `fun` receives every `{:nets_changed, reason}` first and must return `{:cont, socket}` for those messages, otherwise `@active_net` goes stale.
- Any new live_session must list `ActiveNet`, otherwise `@active_net` is missing for `Layouts.app/1` callers.

The one current user of `attach_before/3` is the member operation page (`OperationLive.Show`), which registers `:operation_nets`. On `:session_started`, `:session_ended` and `:operation` it re-queries the nets on the air for that operation; every message, handled or not, returns `{:cont, socket}`. Most of these messages concern other operations, so if the list of net ids is unchanged the socket is left alone. Otherwise the page unsubscribes from nets that left, subscribes to nets that joined (connected sockets only), and recomputes the ranking. Check-ins then arrive on those per-net topics and refresh the ranking through the page's own `handle_info/2`. This feeds the "nearest stations" ranking described in [Tactical call signs and nearest stations](../concepts/tactical-call-signs-and-nearest-stations.md). Because `attach_before/3` must run after `ActiveNet.on_mount/4` has attached its hook, call it from `mount/3`, not from another `on_mount`.

`Layouts.app/1` uses it to add the `net-active` class and `data-active-net` to the header emblem, add a screen-reader note, and point the brand link at `/app/net/:id` instead of `/`. The net console is member-only, so a logged-out visitor is sent through login and back. `active_net_test.exs` covers the emblem lighting up and going dark as nets start and end, the brand link, and the login round trip; it does not exercise `attach_before/3` directly.

## Layouts and components

- **Root layout** (`components/layouts/root.html.heex`) is set by the `:browser` pipeline. It renders the CSRF meta tag, title and description, canonical URL (or `noindex` robots meta when a page assigns `:noindex`), Open Graph/Twitter metadata, JSON-LD Organization markup (with `<` escaped so `</script>` cannot appear), the static CSS/JS with `phx-track-static`, and the **nonce-bearing inline theme script** that sets `data-theme` before first paint. SEO helpers (`meta_description/1`, `social_title/1`, `canonical_url/1`) live in `Layouts`; a page opts in by assigning `:meta_description` or `:noindex` in controller `render/3` or LiveView `mount/3`.
- **`Layouts.app/1`** is the inner layout each template invokes explicitly (`flash`, `current_scope`, `active_net`): skip link, header and nav, mobile menu, tier-aware user menu (Member Portal for logged-in users, Admin link for admins, My Profile for approved and pending members), footer, and `flash_group/1` with client/server-disconnect banners.
- **`theme_toggle/1`** is a component bound to the `ThemeToggle` hook; `CoreComponents` hosts the modal using `phx-hook="Modal"`, and `MapComponents` the Leaflet components.
- **[`MemberHelpers`](../../lib/mc_emcomm_web/live/member_helpers.ex)** names a member in one line (`label/1`: the name, plus the call sign in parentheses when there is one) and builds `{label, id}` select options (`options/1`). The admin operations page and the attendance form on `OperationLive.Show` use it.
- **[`LicenseSyncComponents`](../../lib/mc_emcomm_web/components/license_sync_components.ex)** holds the license-record comparison shared by the member profile and the admin members page: the `review/1` markup and the socket functions behind it (`start/2`, `finish/2`, `choose/2`, `accept/2`). The host page owns the `@sync` assign, passes the `choose_license_changes` and `accept_license_changes` events and the `:license_sync` async result to these functions, and clears `@sync` itself on `cancel_license_sync`. Proposed values stay on the server and events only name fields, so a client cannot submit its own values. The QTH location is never preselected, because saving it shows it to other members.

## Client JavaScript

`assets/js/app.js` builds a single `LiveSocket("/live", ...)` with `_csrf_token` and `tz_offset_minutes` params, merging hooks from two sources: colocated hooks (`phoenix-colocated/mc_emcomm`, e.g. `.SortableRows`, `.CopyIcs`, `.ResetOnSave` declared next to their LiveView) and the named hooks exported by `assets/js/hooks/index.js`:

| Hook | Role |
|---|---|
| `LeafletMap`, `LeafletPicker` | Maps; see [Maps and client hooks](maps-and-client-hooks.md) |
| `Modal` | Opens `<dialog>` via `showModal()`, pushes the `data-on-close` event on cancel/close, restores focus |
| `SightingClient` | Update point 1: on connect pushes `client_env`, then `geolocation` or `geolocation_denied` |
| `ThemeToggle` | Keeps `aria-pressed` in step with the client-only theme state |

`app.js` also registers `Uploaders` (from `assets/js/uploaders.js`) for external uploads, which is why `connect-src` admits the storage origin. Its `dom.onBeforeElUpdated` callback does two jobs:

- It preserves the `open` attribute on an open `<dialog>`. The `Modal` hook opens dialogs with `showModal()`, which sets an `open` attribute the server never renders, so without this the first patch (for example typing into a `phx-change` form) would close the dialog and the hook would report it as cancelled.
- It keeps a file input's chosen file across patches. The server never renders the held file, so a patch would otherwise empty the input while the upload is still pending. The file is kept while the server has an active upload entry (`data-phx-active-refs`). In the opposite case, where a failed upload emptied the input but LiveView's pending copy still holds the file, the copy is cleared too, because a script may not write a file name into an input and trying aborts the patch.

It also shows a topbar progress bar on live navigation, handles keyboard/click events to close header `<details class="dropdown">` menus, exposes `window.liveSocket` for debugging, and in development wires live-reload editor jumping.

## Extension points and cautions

- A new LiveView belongs in an existing live_session chosen by audience; a new tier or gate means a new live_session with `ActiveNet` appended, plus an HTTP pipeline if anonymous users should be rejected before mount. See [Adding a LiveView or route](../workflows/adding-a-liveview-or-route.md).
- New browser pages inherit CSP and no-store automatically. Inline scripts need `nonce={@csp_nonce}`; a new external origin for images, XHR or frames must be added to the policy in `ContentSecurityPolicy`.
- Inbound machine endpoints should get their own pipeline (signature or bearer auth) rather than `:browser`, which would add sessions, CSRF and HTML-only `accepts`.
- Routes with non-GET methods do not store `:user_return_to`.
