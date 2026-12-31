---
type: workflow
title: Adding a LiveView or Route
description: Step-by-step guide to adding a LiveView or controller route in McEmcommWeb - choosing the pipeline and live_session, on_mount gating, stable element IDs, accessibility rules, SEO and robots handling, safe event-param handling, and the tests each gate needs.
tags: [workflow, liveview, router, live_session, on_mount, seo, accessibility, testing]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-31T20:05:15.603Z
sources:
  - id: openwiki-source-eabb0c8e9eb519517e5c57a6
    resource: repo://lib/mc_emcomm_web/active_net.ex
  - id: openwiki-source-10727c619278aea19611875d
    resource: repo://lib/mc_emcomm_web/components/core_components.ex
  - id: openwiki-source-62c3dcd4dcfe2b963d8527b2
    resource: repo://lib/mc_emcomm_web/components/layouts.ex
  - id: openwiki-source-1a849a585fd2f4f7fbbce26c
    resource: repo://lib/mc_emcomm_web/components/layouts/root.html.heex
  - id: openwiki-source-489db8c9861c2ae8b22d0c19
    resource: repo://lib/mc_emcomm_web/controllers/seo_controller.ex
  - id: openwiki-source-18147e476236930fc0456410
    resource: repo://lib/mc_emcomm_web/live/app_live/dashboard.ex
  - id: openwiki-source-c9827791916554caceac2b93
    resource: repo://lib/mc_emcomm_web/live/app_live/profile.ex
  - id: openwiki-source-112ae89c7ab640ca9e77d8c0
    resource: repo://lib/mc_emcomm_web/live/net_live/show.ex
  - id: openwiki-source-0f243c1a2a57ae93a8bc63fe
    resource: repo://lib/mc_emcomm_web/live/operation_live/show.ex
  - id: openwiki-source-a2f2d896f3d61c0e2c8413e4
    resource: repo://lib/mc_emcomm_web/live/param_helpers.ex
  - id: openwiki-source-7c1502762784f74478b88d46
    resource: repo://lib/mc_emcomm_web/live/user_live/settings.ex
  - id: openwiki-source-261217f2975e148683a53ed5
    resource: repo://lib/mc_emcomm_web/live/user_live/two_factor.ex
  - id: openwiki-source-291e64a593dcc1d316bf823a
    resource: repo://lib/mc_emcomm_web/member_auth.ex
  - id: openwiki-source-c440261b7012131fce595b92
    resource: repo://lib/mc_emcomm_web/router.ex
  - id: openwiki-source-c29de7890a9b5fbf025b0ac4
    resource: repo://lib/mc_emcomm_web/user_auth.ex
  - id: openwiki-source-c193d40a6466211099cf8338
    resource: repo://SPEC.md
  - id: openwiki-source-95d72e87c03f686e31dfe910
    resource: repo://test/mc_emcomm_web/controllers/seo_controller_test.exs
  - id: openwiki-source-6dd25bcd89a48e01aa906460
    resource: repo://test/mc_emcomm_web/live_session_auth_test.exs
  - id: openwiki-source-e59349c9483699dbaa56c7a3
    resource: repo://test/mc_emcomm_web/route_policy_test.exs
  - id: openwiki-source-e1f395dcb87108643e23efba
    resource: repo://test/mc_emcomm_web/seo_metadata_test.exs
generated: { by: "claude-code", at: "2026-12-31T20:05:15.603Z" }
---

# Adding a LiveView or Route

This is the checklist for putting a new page behind the router. The decisions are made in this order:

1. Who may see it? That picks the scope, pipeline and `live_session`.
2. How is the gate enforced? Both at the HTTP request and at the socket `on_mount`.
3. How does the page identify itself? That covers title, description, indexing, element IDs and accessibility.
4. Which tests prove the gate and the page?

Agents start from the `add-liveview` skill, which points here and lists what must not be missed (see [Agent Skills](agent-skills.md)). Background on how the pieces compose is in [Web Layer, Router Pipelines and live_sessions](../architecture/web-layer-and-routing.md). The tier definitions are in [Permissions and Tiers](../concepts/permissions-and-tiers.md). The testing conventions are in [Test Strategy](../testing/test-strategy.md). The route table is [`router.ex`](../../lib/mc_emcomm_web/router.ex).

## 1. Choose the audience, scope, pipeline and live_session

Every browser-facing LiveView lives in exactly one `live_session` inside a `scope` that pipes through `:browser`. The router already has one session per audience, so a new page normally joins an existing one instead of creating a new one.

| Audience | URL prefix | Scope pipeline | `live_session` and `on_mount` |
|---|---|---|---|
| Anyone, anonymous included | `/` | `:browser` | `:public`: `UserAuth :mount_current_scope`, then `ActiveNet` |
| QR-scan target that records a visit by a logged-in account | `/a/:public_id/s` | `:browser`, `:sighting` (noindex header, `require_authenticated_user`, `RecordSighting`) | `:sighting`: `UserAuth :require_authenticated`, then `ActiveNet` |
| Approved members and admins | `/app` | `:browser`, `:require_authenticated_user` | `:member`: `MemberAuth :require_member`, then `ActiveNet` |
| Pending and approved members, and admins: own profile only | `/app/profile` | `:browser`, `:require_authenticated_user` | `:profile`: `MemberAuth :require_profile`, then `ActiveNet` |
| Admins only | `/admin` | `:browser`, `:require_authenticated_user` | `:admin`: `MemberAuth :require_admin`, then `ActiveNet` |
| Any logged-in user (account settings) | `/users/settings...` | `:browser`, `:require_authenticated_user` | `:require_authenticated_user`: `UserAuth :require_authenticated`, then `ActiveNet` |
| Login, registration, and other pre-auth flows | `/users/...` | `:browser` | `:current_user`: `UserAuth :mount_current_scope`, then `ActiveNet` |
| OAuth consent screen | `/oauth/authorize` | `:browser`, `:require_authenticated_user` | `:oauth_consent`: `UserAuth :require_authenticated`, then `ActiveNet` |

Rules that follow from the router:

- **Put the route under the right prefix.** `/app/*` is the member tier and `/admin/*` is the admin tier. Placing a member page inside the `:admin` session, or the reverse, changes who can reach it. Placing it in `:public` removes the gate entirely.
- **Always mount `McEmcommWeb.ActiveNet`.** Every `live_session` lists it last. The layout reads `@active_net` to pulse the header emblem while a net is on the air, and `Layouts.app` takes `active_net={@active_net}`. A session without the hook would crash any page that renders the standard layout.
- **JSON, webhook and machine routes are not LiveViews.** They use `:mcp_api` / `:mcp_auth` for MCP and OAuth, `:resend_webhook` for signed webhooks, and no pipeline for `/healthz/*`, `/robots.txt` and `/sitemap.xml`. Use a controller for these, and pick the pipeline by authentication mechanism (signature, bearer token, none). Do not reuse `:browser`, because it sets session, CSRF and a per-request CSP nonce.
- **A route that is not a LiveView needs its own HTTP gate.** `/dev/dashboard` (LiveDashboard) pipes through `:require_authenticated_user` and `:require_admin_user`. LiveDashboard is not in a project `live_session`, so no `on_mount` hook protects it. Reaching a LiveView in another `live_session` always costs a full HTTP request, so the plug pipeline is the only gate there.
- **Variants of one page are separate `live` lines.** Admin operations map `/operations`, `/operations/new`, `/operations/:id/edit` and `/operations/:id/copy` to `AdminLive.OperationIndex` with the live actions `:index`, `:new`, `:edit` and `:copy`. Use this pattern instead of a separate module when the pages share a list.
- **Use verified routes.** Reference paths as `~p"/app/directory"` so a typo or a removed route fails at compile time (the project compiles with `--warnings-as-errors`).

## 2. Enforce the gate at both layers

Authorization works in two places, and a new member or admin page gets both from its scope and `live_session` without extra code.

```mermaid
flowchart TD
  A["GET /app/new-page"] --> B["Router: :browser pipeline"]
  B --> C{"require_authenticated_user plug"}
  C -- "no user" --> D["Store user_return_to, redirect to /users/log-in"]
  C -- "user present" --> E["live_session :member on_mount"]
  E --> F{"MemberAuth :require_member"}
  F -- "anonymous" --> G["redirect to /users/log-in"]
  F -- "not approved and not admin" --> H["flash error, redirect to /"]
  F -- "approved member or admin" --> I["ActiveNet hook, then LiveView mount"]
```

Caption: the two-layer gate for a member page. The plug runs on the HTTP request, and the `on_mount` hook runs again for the disconnected render, the socket connect and live navigation.

How each layer behaves:

- **HTTP plug (`UserAuth.require_authenticated_user/2`).** It rejects an anonymous visitor on the HTTP request and, for `GET` requests, stores the requested path in the session as `:user_return_to`. After login the visitor therefore lands on the page they asked for. It is attached to `/app`, `/admin`, `/users/settings` and `/oauth` scopes.
- **`on_mount` hook (`MemberAuth`).** `:require_member`, `:require_profile` and `:require_admin` first run `UserAuth.on_mount(:require_authenticated, ...)`, which assigns `current_scope` and redirects an anonymous visitor to `/users/log-in`. They then check the tier. A failed tier check halts the socket with an error flash and a redirect to `/`. The hooks exist because navigation over the socket between pages in one `live_session` does not re-run plugs. The same hooks read the scope again before every event, so a user who loses the tier is redirected on their next click. Hiding a link is never the gate.
- **Tier predicates.** `:require_member` passes when `Scope.approved_member?/1` or `Scope.admin?/1` is true. `:require_profile` also passes a pending member (`Scope.profile_holder?/1`); it is only for a member's own profile. `:require_admin` needs `Scope.admin?/1`, which is true for `is_admin` users and for position-derived admins. An admin without an approved member profile can still enter `/app`.
- **Public pages still mount a scope.** `:public` uses `UserAuth :mount_current_scope`, which assigns `current_scope` from the session token. That value is `nil` for a visitor with no matching user. Public LiveViews must not assume a user is present.
- **Authorize data as well as pages.** The project rule is that checks live in the query or context, not only in the template. A public LiveView must call a context function that filters by visibility, for example `OperationLive.PublicShow` on `/operations/:id`. Do not hand a public page a record and hide fields in HEEx.

- **Recent authentication for a sensitive page.** `UserAuth` has a `:require_sudo_mode` clause that redirects to the login page unless the user authenticated within the last 10 minutes. It is attached by the page and not by the router: `UserLive.Settings` and `UserLive.TwoFactor` each declare `on_mount {McEmcommWeb.UserAuth, :require_sudo_mode}`. The clause reads `current_scope.user`, so the page must also sit in a `live_session` that requires a login.

A new gate type is a new `on_mount` clause, or a new hook module, that returns `{:cont, socket}` or `{:halt, socket}`. Add the clause first. Then reference it in the `live_session` list ahead of `ActiveNet` if it applies to every page there, or declare it in the page's own module if it applies to one page.

### Handling `ActiveNet` messages

`ActiveNet.on_mount/4` assigns `@active_net`, subscribes to the global `nets` topic only when the socket is connected, and attaches a `:handle_info` hook named `:active_net`. That hook re-reads the active net on `{:nets_changed, :session_started | :session_ended}`, **halts** on every `{:nets_changed, _}` message, and passes any other message on. A plain `handle_info/2` in the LiveView therefore never sees any `{:nets_changed, _}` message (the SPEC PubSub contract lists the reasons: `:session_started`, `:session_ended`, `:keyword`, `:operation`, `:checkin`, `:aprs_checkin`).

If the page needs those messages, do not use a bare `attach_hook/4`. It would run after the `ActiveNet` hook, which has already halted. Call `ActiveNet.attach_before/3` from `mount/3`:

```elixir
socket
|> ActiveNet.attach_before(:operation_nets, &handle_nets_changed/2)
```

`attach_before(socket, name, fun)` detaches the `:active_net` hook, attaches `fun` under `name`, then re-attaches the `ActiveNet` hook behind it. Rules for `fun`:

- It receives every `{:nets_changed, reason}` before `ActiveNet` does, and it must return `{:cont, socket}` for them. Returning `{:halt, ...}` would starve `ActiveNet` and leave `@active_net` stale.
- It runs before `@active_net` is re-assigned on `:session_started` and `:session_ended`, so query `Net` rather than reading `@active_net` in it.
- It must run after `ActiveNet.on_mount/4`, which is why it is called from `mount/3` and not from another `on_mount` hook. `name` must be an atom and `fun` a two-arity function.
- The only current caller is `OperationLive.Show` (`:operation_nets`, reacting to `:session_started`, `:session_ended` and `:operation`; see [Tactical call signs and nearest stations](../concepts/tactical-call-signs-and-nearest-stations.md)).

Pages that only need check-in traffic for one net avoid the hook entirely by subscribing to the per-session topic (`Net.subscribe(session.id)`), as `NetLive.Show` does. Unsubscribe from per-session topics that the page stops following.

## 3. Write the LiveView

Use [`AppLive.Dashboard`](../../lib/mc_emcomm_web/live/app_live/dashboard.ex) as the smallest correct example: `use McEmcommWeb, :live_view`, `mount/3` assigns `page_title`, and `render/1` wraps everything in `<Layouts.app flash={@flash} current_scope={@current_scope} active_net={@active_net}>`. The `current_scope` and `active_net` assigns come from the `live_session` hooks, so the LiveView does not mount them itself.

Conventions to follow:

- **Always set `page_title`.** The root layout renders it through `live_title` with the site suffix. The same value feeds the `og:title` and `twitter:title` tags through `Layouts.social_title/1`.
- **Wrap in `Layouts.app`.** The layout provides the skip link, the `main#main-content` landmark, the labelled nav and the flash region. Skipping it breaks the accessibility contract below.
- **Prefer `navigate` and `patch` links to real routes.** Use `<.link navigate={~p"/app/profile"}>`. Navigating inside the same `live_session` does not remount the whole page and does not re-run plugs. That is why the `on_mount` gate matters.
- **Subscribe to PubSub only when `connected?(socket)`.** `ActiveNet` and `NetLive.Show` both do this, so the disconnected HTTP render does not open subscriptions.

### Event parameters: use `ParamHelpers`

Payloads from `phx-click`, `phx-value-*` and URL params are client-controlled. [`McEmcommWeb.ParamHelpers`](../../lib/mc_emcomm_web/live/param_helpers.ex) exists so that a malformed id is ordinary input rather than a crash:

- `ParamHelpers.id/1` returns the integer id for an integer or a fully numeric string, and `nil` for anything else, including a number too wide for a `bigint` id. `String.to_integer/1` would raise on bad input, and Postgrex on the wide number, and either would take the LiveView process down.
- `ParamHelpers.known_id/2` additionally requires that the id belongs to one of the records the socket already rendered. This stops handlers from acting on ids the page never offered. It also stops a per-record upload name such as `:"course_evidence_#{id}"` from creating unbounded atoms out of event payloads. `AppLive.Profile` uses it for capability and course events.
- Handle the `nil` result explicitly (decline the event, or flash an error) instead of passing it down to a context function.

No page calls `String.to_integer/1` on an id from the client. `NetLive.Show` ignores or refuses a bad check-in, member or operation id, and the public operation page answers one with the same redirect as an operation that is not public.

## 4. Stable element IDs for tests

Tests assert against key element IDs and semantic selectors, never raw HTML (`MC0005`). `template_contract_test.exs` fails for a form without an id, an id that nothing defines, and an event without a handler. So that a test can find an element:

- Give each form, list, modal and key link a deterministic `id`. Existing examples are `#dashboard-directory`, `#leadership-list` and `#position-<id>` on the About page, `#registration_form`, and `#nav-home`.
- Give each repeated row an id derived from the record (`position-#{position.id}`), so a test can target one row.
- Keep ids unique per page. Where a component repeats, give child ids a prefix, as input errors do with `<id>-error-<n>`.
- Add the ID in the same change as the test that uses it. The existing dashboard test checks only visible copy. Prefer `has_element?(lv, "#dashboard-directory")` for anything structural.

## 5. Accessibility conventions (SPEC §23)

Accessibility is a requirement, and the layout, component and LiveView tests keep it enforced. For a new page:

- **Structure.** Render inside `Layouts.app` so the page has the skip link (`#skip-to-content` to `main#main-content`), a single `<main>`, and `<nav aria-label="Main">`. Group related controls in `<section aria-labelledby>` with a visible heading.
- **Forms.** Use the shared `<.input>` component and give every input a visible `<label for>`, or an `aria-label` where a label would be redundant. A field with errors carries `aria-invalid="true"` and `aria-describedby` that lists `<id>-error-<n>`. The component does this when you pass it a form field.
- **Buttons and links.** Action-only controls are `<button>`, never `<a phx-click>` without `href`. Navigation is a real `<a href>` (`<.link navigate>`), including inside clickable table rows. A button repeated per row needs a per-row accessible name: visible text plus an `.sr-only` suffix, or an `aria-label` naming the record.
- **Dialogs.** Use the `<.modal>` component only, so focus trapping, Escape, `aria-labelledby` and the single `on_close` event are inherited.
- **Pointer-only widgets need an equivalent.** A map picker pairs the canvas (`role="application"`) with a latitude/longitude form. A read-only map is `role="region"` with a name, and the page lists the same places in text. See [Maps and client hooks](../architecture/maps-and-client-hooks.md).
- **Live regions and icons.** Flash messages go through the layout's `#flash-group`. Search results that update in place belong in an `aria-live="polite"` region. Heroicons are `aria-hidden`, and an icon-only control has an `aria-label`. An external link that opens a new tab includes `<.new_tab_note />`.

## 6. SEO and robots implications

Search metadata is emitted by the root layout from socket or conn assigns, so a LiveView controls it in `mount/3` (the disconnected render passes the socket assigns to the root layout).

| Assign | Effect |
|---|---|
| `page_title` | `<title>` with site suffix, plus `og:title` / `twitter:title` as "Title · Monroe County ARES/RACES" |
| `meta_description` | The `description`, `og:description` and `twitter:description` tags. Without it the organization-wide default blurb is used. |
| `noindex: true` | Replaces the canonical link with `<meta name="robots" content="noindex, nofollow">` |

Decision guide:

- **A public page meant to be found** sets `page_title` and its own `meta_description` (the public About, Training, Resources, Calendar, Donations and Operations pages all do). It gets a canonical link and no robots tag by default. A public operation detail page uses the operation's own description. Add the path to `SeoController`'s `@public_paths` list so it appears in `/sitemap.xml`. Dynamic public records need their own query in `SeoController.sitemap/2`, as public operations do, and they must filter for publicly visible records only.
- **A private or transient page** (login, email confirmation and claim, two-factor challenge, OAuth consent, sighting page) assigns `noindex: true`. This keeps it out of indexes even when a crawler reaches it.
- **Anything under `/app`, `/admin`, `/dev`, `/a/` or `/users/`** is already covered by `robots.txt`. `Allow: /users/register` is the one exception. A new page under those prefixes needs no `robots.txt` change. A new top-level private prefix does: add a `Disallow` line to `SeoController.robots/2` and set `noindex` on its pages. The member and admin tiers also reject crawlers because they require a login.
- **A route with a side effect on visit** needs an HTTP-level header as well as the tag. The sighting route records a row on the disconnected render, so its pipeline `:sighting` adds `x-robots-tag: noindex, nofollow` first, then requires login, then runs `RecordSighting`. Putting the authentication plug ahead of the side effect is what guarantees an anonymous request (a crawler included) records nothing; the header also goes out on the login redirect and reaches crawlers that never parse the meta tag, and `robots.txt` disallows the prefix too.
- **Caching.** Every `:browser` response is `cache-control: no-store`, because each carries a CSP nonce, a CSRF token and the session cookie. Do not add a CDN-cacheable HTML route inside `:browser`. The `robots.txt` and `sitemap.xml` controllers sit outside it, and they send `public, max-age=3600`.

## 7. Tests per gate

The model is [`live_session_auth_test.exs`](../../test/mc_emcomm_web/live_session_auth_test.exs): one authorization test per gate rule, driving `live/2` and asserting on `{:error, {:redirect, %{to: ...}}}`, so it tests the mount-time gate and not only the rendered page. `route_policy_test.exs` then checks every route: one outside `/app` and `/admin` fails until you list who may reach it. For a new page, write tests for each outcome of its `live_session`:

| Gate | Cases to cover | Expected outcome |
|---|---|---|
| `:public` | Anonymous `live(conn, ~p"/path")` | `{:ok, _view, html}` |
| `:member` | Anonymous | redirect to `/users/log-in` |
| | Logged-in user with no member profile (`AccountsFixtures.user_fixture/0`) | redirect to `/` |
| | Pending member (`McEmcommFixtures.pending_member_fixture/0`) | redirect to `/` |
| | Approved member (`member_fixture/0`) | mounts |
| | Admin without a member profile (`admin_scope_fixture/0`) | mounts |
| `:profile` | Pending or approved member, admin | mounts |
| | Anonymous; rejected, inactive or profile-less user | redirect |
| `:admin` | Anonymous | redirect to `/users/log-in` |
| | Approved non-admin member | redirect to `/` |
| | Admin | mounts |

Test conventions:

- Use `McEmcommWeb.ConnCase`, `Phoenix.LiveViewTest` and `log_in_user/2`. Build users through fixtures that call real context functions, because `member_fixture/1` reaches `:approved` through a real admin transition.
- Use `async: true` unless the test touches global state (see [Test Strategy](../testing/test-strategy.md)).
- Add feature tests for the page next to the gate tests, under `test/mc_emcomm_web/live/<area>_live/`. Select with `has_element?/2`, `element/2` and `form/3` on the IDs you added. Check accessibility attributes with the same selectors, as the layout and component tests do.
- For a data-driven public page, add a visibility test that seeds one public and one members-only record and asserts only the public one appears.
- **SEO tests.** [`seo_metadata_test.exs`](../../test/mc_emcomm_web/seo_metadata_test.exs) fetches pages with `get/2`, parses with `LazyHTML` and asserts on `meta[name='description']`, `og:*`, `link[rel='canonical']` and `meta[name='robots']`. For a new public page assert its own description and that `robots` is absent. For a `noindex` page assert `content="noindex, nofollow"` and that no canonical link exists. For a route with a header, assert `get_resp_header(conn, "x-robots-tag")`. `seo_controller_test.exs` already iterates `SeoController.public_paths/0`, so a page added to the list is checked in the sitemap automatically. A new `robots.txt` rule needs its own assertion there.

## Checklist

1. Pick the audience, then the scope prefix, pipeline and existing `live_session`.
2. Add `live "/path", Module, :action` to that session, using verified routes elsewhere.
3. In the LiveView: `use McEmcommWeb, :live_view`, set `page_title` (and `meta_description` or `noindex`), and render inside `Layouts.app`.
4. Coerce event ids with `ParamHelpers`, and subscribe to PubSub only when connected. If the page needs `{:nets_changed, _}` reasons other than start/end, attach its hook with `ActiveNet.attach_before/3` from `mount/3`.
5. Put stable IDs on forms, lists, rows and key links, and follow SPEC §23 for labels, buttons, dialogs and map equivalents.
6. For a public page, add it to `@public_paths`. For a private page, check that `robots.txt` already covers the prefix.
7. Add one gate test per outcome, the page's feature tests, and SEO assertions. Then run `mix precommit`.
