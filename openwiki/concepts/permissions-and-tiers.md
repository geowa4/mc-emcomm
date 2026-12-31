---
type: concept
title: Permissions, Tiers and Scope
description: How the app's three access tiers (public, member, admin) are derived from Accounts.Scope and enforced by live_session on_mount gates, including the public operation view, net and tactical call sign editing rules, the expected redirect for each failure, and the rule that admin-only sighting columns are gated in the query layer.
tags: [permissions, authorization, scope, live_session, admin, member-auth, nets, tactical-call-signs, operations]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-31T20:05:15.603Z
sources:
  - id: openwiki-source-eabb0c8e9eb519517e5c57a6
    resource: repo://lib/mc_emcomm_web/active_net.ex
  - id: openwiki-source-69480306046e3db56bbb216f
    resource: repo://lib/mc_emcomm_web/live/admin_live/operation_index.ex
  - id: openwiki-source-23b10bb375ab1f820f00d366
    resource: repo://lib/mc_emcomm_web/live/inventory_live/show.ex
  - id: openwiki-source-115ebdcb14c413bd2ee3071c
    resource: repo://lib/mc_emcomm_web/live/net_live/console.ex
  - id: openwiki-source-112ae89c7ab640ca9e77d8c0
    resource: repo://lib/mc_emcomm_web/live/net_live/show.ex
  - id: openwiki-source-64ceb1e2a575c7da76ad1f00
    resource: repo://lib/mc_emcomm_web/live/operation_live/public_show.ex
  - id: openwiki-source-0f243c1a2a57ae93a8bc63fe
    resource: repo://lib/mc_emcomm_web/live/operation_live/show.ex
  - id: openwiki-source-291e64a593dcc1d316bf823a
    resource: repo://lib/mc_emcomm_web/member_auth.ex
  - id: openwiki-source-c440261b7012131fce595b92
    resource: repo://lib/mc_emcomm_web/router.ex
  - id: openwiki-source-c29de7890a9b5fbf025b0ac4
    resource: repo://lib/mc_emcomm_web/user_auth.ex
  - id: openwiki-source-96fbceb5bf2216a96b872a24
    resource: repo://lib/mc_emcomm/accounts/scope.ex
  - id: openwiki-source-bf3e13f95782860e6b56461c
    resource: repo://lib/mc_emcomm/mcp/tools/assign_net_control.ex
  - id: openwiki-source-9cd77c6023a8c3c0dd6d5183
    resource: repo://lib/mc_emcomm/mcp/tools/check_out_station.ex
  - id: openwiki-source-f0b6e3b9d356cd0a55af7f7d
    resource: repo://lib/mc_emcomm/mcp/tools/edit_checkin.ex
  - id: openwiki-source-ea740fc230b09dc20bbe9500
    resource: repo://lib/mc_emcomm/mcp/tools/positions.ex
  - id: openwiki-source-f0afe76aa9dbdb89f1e3f95f
    resource: repo://lib/mc_emcomm/mcp/tools/registry.ex
  - id: openwiki-source-93bf110b38c78bcb4da64923
    resource: repo://lib/mc_emcomm/mcp/tools/rename_net.ex
  - id: openwiki-source-4bfb8ae480df96b909512ab9
    resource: repo://lib/mc_emcomm/mcp/tools/set_net_aprs_keyword.ex
  - id: openwiki-source-c04e86037052b77a603b4744
    resource: repo://lib/mc_emcomm/mcp/tools/set_net_operation.ex
  - id: openwiki-source-38cb76ab9fa769fca68c9f56
    resource: repo://lib/mc_emcomm/mcp/tools/set_net_tactical_call_sign.ex
  - id: openwiki-source-44112fc7b697524c2a050bd9
    resource: repo://lib/mc_emcomm/mcp/tools/set_op_tactical_call_sign.ex
  - id: openwiki-source-440e68efddbb4dc5a0a676fc
    resource: repo://lib/mc_emcomm/mcp/tools/vacate_net_control.ex
  - id: openwiki-source-68120bc981fe8db39036d319
    resource: repo://lib/mc_emcomm/members.ex
  - id: openwiki-source-f876933f57c8d63be4dc43b4
    resource: repo://lib/mc_emcomm/net.ex
  - id: openwiki-source-f51569143a29794cae9000c6
    resource: repo://lib/mc_emcomm/oauth/scopes.ex
  - id: openwiki-source-44a1ee6ac714bb94da35c5b8
    resource: repo://lib/mc_emcomm/operations.ex
  - id: openwiki-source-ed000add9b11fc12a00da059
    resource: repo://lib/mc_emcomm/sightings.ex
  - id: openwiki-source-c193d40a6466211099cf8338
    resource: repo://SPEC.md
  - id: openwiki-source-6dd25bcd89a48e01aa906460
    resource: repo://test/mc_emcomm_web/live_session_auth_test.exs
  - id: openwiki-source-1e58d24aacb4bc9700c42ff0
    resource: repo://test/mc_emcomm_web/plugs/record_sighting_test.exs
  - id: openwiki-source-e59349c9483699dbaa56c7a3
    resource: repo://test/mc_emcomm_web/route_policy_test.exs
  - id: openwiki-source-8b844c12b65cdd4d7c609d9b
    resource: repo://test/mc_emcomm_web/state_invariants_test.exs
  - id: openwiki-source-771f97fd17492c9073b2c29c
    resource: repo://test/mc_emcomm/mcp/net_checkin_tools_test.exs
  - id: openwiki-source-7ec511b76b3b710ccb295e49
    resource: repo://test/mc_emcomm/mcp/position_tools_test.exs
generated: { by: "claude-code", at: "2026-12-31T20:05:15.603Z" }
---

# Permissions, Tiers and Scope

The app has three tiers on a single account model: **public** (anonymous), **member** (authenticated *and* `members.status = approved`), and **admin**. A **pending** member is not a fourth tier: a pending profile opens only that person's own profile, on the web and through the connector. The tier is never stored as one field. It is computed from an `McEmcomm.Accounts.Scope` struct that is assigned as `current_scope` on every conn and socket. Route access is then enforced by `live_session` `on_mount` hooks, not by hiding links. The normative rules are in `SPEC.md` §3.

Related pages: [Web layer and routing](../architecture/web-layer-and-routing.md), [Membership and accounts](membership-and-accounts.md), [Operations and RSVPs](operations-and-rsvps.md), [Security hardening](security-hardening.md), [MCP connector](../integrations/mcp-connector.md).

## Accounts.Scope: the single source of tier truth

`Scope` (`lib/mc_emcomm/accounts/scope.ex`) is a struct with `user`, `member`, and `position_admin`.

- `Scope.for_user/1` loads the user's member profile once via `Members.get_member_by_user_id/1` and precomputes `position_admin`. Call sites therefore need no further query. `for_user(nil)` returns `nil`.
- `approved_member?/1` is true only when the loaded member has status `:approved`.
- `pending_member?/1` is true for status `:pending`, and `profile_holder?/1` for an approved or pending member.
- `admin?/1` is true in either of two independent cases:
  1. `users.is_admin` is true. It is set only through `Accounts.promote_to_admin/1` or `McEmcomm.Release.promote_admin/1`, and is never castable from user input.
  2. `position_admin` is true: the user is an approved member holding a leadership position with `grants_admin = true`. `Members.holds_admin_position?/1` does this check with a join on member positions and positions.
- An admin does not need a member profile at all. Be aware of the consequence: an admin with no approved profile passes the route gates, but features that act *as a member* (see below) need `current_scope.member` and refuse them.

Position-derived admin follows the position. It appears on assignment and disappears when the position is vacated, reassigned, or the holder leaves approved status. Leaving approved status deletes the member's position assignments in the same transaction. The `:approved` check in `Scope.position_admin?/1` is only defense in depth.

Granting admin this way is a browser-only action. The MCP position tools can neither set nor clear `grants_admin`, and refuse to assign, vacate or delete a position that has it. The one connector call that can remove position-derived admin is `transition_member`, because leaving approved status vacates every position. See [MCP Connector](../integrations/mcp-connector.md).

Because the scope is computed per request (plug) or per socket mount (`mount_current_scope`), a demotion takes effect on the next request or mount. A page that is already open is re-evaluated too: in the `:member`, `:profile` and `:admin` sessions, `MemberAuth` reads the scope again (`Scope.refresh/1`) before every event and redirects when the tier no longer holds. A log-out or session deletion also broadcasts `disconnect` on the session topic.

## Condensed permissions matrix

| Capability | public | member | admin |
|---|---|---|---|
| Home, About, Training, Calendar, Donations, public documents | yes | yes | yes |
| `/operations` list and `/operations/:id` summary (public-visibility operations only; title, time, description) | yes | yes | yes |
| Members-only documents | no | yes | yes |
| Operations portal: full detail, locations, routes, attachments, tactical call sign plan, RSVPs, attendance (`/app/operations`) | no | yes | yes |
| RSVP and "Mark my attendance" | no | yes (approved member profile) | only with an approved member profile |
| Operations CRUD and tactical call sign plan editing (`/admin/operations`) | no | no | yes |
| Asset sighting form (`/a/:public_id/s`: image, name, form only) | no (log in first; any logged-in account, approved or not) | yes | yes |
| Inventory list and detail with submitted sightings (`/app/inventory`) | no | yes | yes |
| Sighting log with the visiting account and IP/UA/client-hint/geolocation columns, sighting map | no | no | yes |
| Asset CRUD and QR codes (`/admin/inventory`) | no | no | yes |
| Net console and net pages (`/app/net`, `/app/net/:id`), past nets | no | yes (any approved member) | yes (view and edit) |
| Start a net, take or assign net control | no | yes (approved member profile) | only with an approved member profile |
| Edit a check-in's tactical call sign on a net | no | yes (any approved member) | yes |
| Own profile, capabilities, courses, certifications, emergency contact (`/app/profile`; a pending member too) | no | own | own |
| Sync a profile from license records (approved members only) | no | own | any approved member |
| Frequency list and ICS 205 radio plans, view and print | no | yes | yes |
| Frequency list and radio plan editing | no | no | yes |
| Record another member's attendance | no | no | yes |
| Correct a mistyped email or call sign | no | no | yes |
| Member directory (`/app/directory`) | no | yes | yes |
| Catalog CRUD, membership approvals and audit, emergency contacts, leadership positions | no | no | yes |
| Account settings, password, email, two-factor | own (any authenticated user) | own | own |
| LiveDashboard `/dev/dashboard` | no | no | yes, in every environment |
| MCP member tools (scopes `emcomm:member`, `emcomm:operations`) | no | yes | yes |
| MCP admin tools (role `:admin`; scopes `emcomm:membership` or `emcomm:operations`) | no | no | yes |
| OAuth consent `/oauth/authorize` | log in first | own | own |
| Health endpoints, `robots.txt`, `sitemap.xml` | yes | yes | yes |

## Enforcement: live_session gates

`router.ex` groups routes into `live_session` scopes. Each has its own `on_mount` hook list.

| live_session | Paths | Hook | Who passes |
|---|---|---|---|
| `:public` | `/about`, `/training`, `/resources`, `/calendar`, `/donations`, `/operations`, `/operations/:id` | `UserAuth :mount_current_scope` | everyone |
| `:sighting` | `/a/:public_id/s` | `UserAuth :require_authenticated` (plus the `:sighting` pipeline, which runs `require_authenticated_user` before recording the visit) | any logged-in account; anonymous scans go to `/users/log-in` and return |
| `:member` | `/app/*` (dashboard, directory, operations, frequencies, inventory, net) | `MemberAuth :require_member` | approved member **or** admin |
| `:profile` | `/app/profile` | `MemberAuth :require_profile` | pending or approved member, **or** admin |
| `:admin` | `/admin/*` | `MemberAuth :require_admin` | admin only |
| `:require_authenticated_user` | `/users/settings*` | `UserAuth :require_authenticated` | any logged-in user |
| `:oauth_consent` | `/oauth/authorize` | `UserAuth :require_authenticated` | any logged-in user |
| `:current_user` | register, log-in, two-factor challenge | `UserAuth :mount_current_scope` | everyone |

Every `live_session` also mounts `McEmcommWeb.ActiveNet`. It is not a gate: it only assigns `@active_net` (the latest net on the air) and subscribes to net start/end broadcasts so the header can show the active-net emblem, including to anonymous visitors on public pages. The net itself is only linked to `/app/net/:id`, which stays behind the member gate.

Every protected group is guarded twice:

1. **HTTP pipeline.** `/app`, `/admin`, `/oauth`, and `/dev` pipe through `UserAuth.require_authenticated_user/2`. It rejects an anonymous request before any LiveView mounts. For GET requests it stores the current path in `:user_return_to`, so login returns the user to the page they wanted. The plug redirects to `/users/log-in` with "You must log in to access this page."
2. **`on_mount` hook.** The hook repeats the check for socket (live) navigation and adds the tier test. `MemberAuth.on_mount/4` first runs `UserAuth.on_mount(:require_authenticated, ...)`. If that halts, the halt passes through unchanged. Otherwise it applies the member, profile or admin check. This is what makes `/app/*` and `/admin/*` unreachable for the wrong tier, not merely unlinked. The same hook attaches the per-event re-check described above.

`/dev/dashboard` is a non-LiveView-session route, so it uses `MemberAuth.require_admin_user/2`, a plug that checks `Scope.admin?/1`. LiveDashboard exposes process state, ETS contents, and the application environment (Resend key, webhook secret, database URL). Registration is open, so being logged in is not enough. This applies in every environment.

```mermaid
flowchart TD
    A["Request to /app or /admin"] --> B{"current_scope has a user?"}
    B -- "no" --> L["redirect to /users/log-in, flash: You must log in"]
    B -- "yes" --> C{"Route group"}
    C -- "/app" --> D{"approved member or admin?"}
    C -- "/admin" --> E{"Scope.admin? true"}
    D -- "yes" --> OK["mount LiveView"]
    D -- "no" --> R1["redirect to /, flash: approved member required"]
    E -- "yes" --> OK
    E -- "no" --> R2["redirect to /, flash: administrator required"]
```

## Expected redirect outcomes

| Visitor | `/app` | `/admin` |
|---|---|---|
| Anonymous | `/users/log-in` | `/users/log-in` |
| Logged in, no member profile | `/` ("You must be an approved member to access this page.") | `/` ("You must be an administrator to access this page.") |
| Pending member | `/` (approved-member message), except `/app/profile` | `/` (administrator message) |
| Rejected or inactive member | `/` (approved-member message) | `/` (administrator message) |
| Approved member, not admin | allowed | `/` (administrator message) |
| Admin, with or without a member profile | allowed | allowed |

A denied user always lands on `/` with an error flash, never a 403 page. `MemberAuth.deny/2` implements this with `put_flash` and `redirect`.

## Operations: public view versus member view

The same operation record has two audiences with different routes and different loaded data.

- **Public** (`/operations`, `/operations/:id`, `OperationLive.PublicIndex` / `PublicShow`): only operations with `visibility == :public` are reachable. `PublicShow` fetches the operation, and if the visibility is not `:public`, the id does not exist, *or* the id is not an integer, it flashes "That operation isn't public." and navigates to `/operations`, so a private operation is indistinguishable from a missing one. The view renders only title, time window, and description (and a meta description). Locations, routes, attachments, RSVPs, attendance, and tactical call signs are not rendered, even though `Operations.get_operation/1` preloads them. The sitemap likewise lists only public operations.
- **Member** (`/app/operations/:id`, `OperationLive.Show`): reachable by any approved member or admin, and it does **not** filter by `visibility`; members see private operations too. It shows locations with a geofence radius, routes with downloadable GPX attachments (attachments are served through a presigned storage URL created on click), the planned tactical call sign list, RSVP counts and the member names, call signs and notes behind them, recorded attendance, and the "nearest stations" ranking drawn from nets on the air for that operation (via `ActiveNet.attach_before/3` so it still sees `{:nets_changed, _}` messages).
- **Acting as a member.** The "Mark my attendance" button and the RSVP form render only when `current_scope.member` is present with status `:approved`. An admin without an approved profile can read the page but cannot RSVP or record attendance. RSVPs also close once the operation window ends (`Operations.rsvp/3` returns `{:error, :operation_ended}`), and attendance opens when it starts (`{:error, :not_started}` before that).
- **Editing** an operation, its locations, attachments, routes, and tactical call sign plan is only under `/admin/operations*` (`AdminLive.OperationIndex`, `:admin` live_session). The planning form offers only approved members (`Members.list_members(status: :approved)`).

## Nets and tactical call signs

Nets live under the `:member` gate (`/app/net` console, `/app/net/:id`), so the tier check is "approved member or admin". Finer rules live in `McEmcomm.Net`, not in the router:

- **Starting a net** requires an approved member profile. `Net.start_session/2` pattern-matches `%Member{status: :approved}`, and the console refuses with "Only approved members may start a net." otherwise, so an admin with no profile can browse the console but not start a net. The starter becomes the initial net control and, if the member has a call sign, the first check-in. A net can be assigned only to an operation whose window contains the present (`validate_operation_in_progress/1`).
- **Net control is advisory, not a permission.** Any user who can open `/app/net/:id` can rename the net, change its APRS keyword, edit or check out any check-in, assign or vacate net control, reassign the operation, and end the net. There is no "only net control may do this" check. Assigning net control requires an approved member (`Net.assign_net_control/2` returns `{:error, :not_approved}` for others), and "Take net control" needs a member profile on the scope. Net control is vacated automatically when its holder checks out or stops being approved. The connector follows the same rule: `rename_net`, `set_net_aprs_keyword`, `set_net_operation`, `edit_checkin`, `check_out_station`, `assign_net_control`, `vacate_net_control` and `end_net` have role `:member`, and each needs an approved member profile.
- **Tactical call signs** (§33) are the names stations go by on a net (for example `SAG1`). They have two editing paths with different tiers:
  - **Operation plan, admin only.** `Operations.set_tactical_call_sign/3` maps one tactical call sign to one member per operation (case-insensitive) and removes it when blank. It is reachable from the `:admin` operation editor and from the MCP tool `set_op_tactical_call_sign` (role `:admin`, scope `emcomm:operations`; the tool also refuses to plan a name for a member who is not approved, though removal is always allowed). Changing the plan does not rename a station already on the air.
  - **Live net, any approved member.** The check-in form and the edit-check-in form on `NetLive.Show`, `Net.update_checkin/3`, `Net.set_tactical_call_sign/3`, and the MCP tools `set_net_tactical_call_sign` (net must still be on the air) and `edit_checkin` (also after the net has ended) can name or clear a station. Both tools have role `:member` and scope `emcomm:member`, and require an approved member profile. A name is refused ("is already in use on this net by …") if another station with an open check-in holds it; the same call sign holding it on several open check-ins is allowed. Correcting the call sign of a named check-in on the air is held to the same rule.
  - **Inheritance, not a privilege.** On check-in without an explicit name, the station keeps the name from its last stint on that net, else the one planned for the matched member on the net's operation, and drops a carried-over name that someone else has since taken. Assigning a net to an operation fills in planned names for stations on the air that have none.
- Tactical call signs are shown only inside member-tier pages (the net pages and `/app/operations/:id`) and the member MCP tools; the public operation view never exposes them.

## Tests

`test/mc_emcomm_web/live_session_auth_test.exs` has one test group per gate and asserts the outcomes above. It uses `live/2` and matches `{:error, {:redirect, %{to: ...}}}`. It covers:

- Anonymous access to `/about`.
- Anonymous, no-profile, pending, approved, and admin-without-profile cases on `/app`.
- Anonymous, approved-non-admin, and admin cases on `/admin`.
- The `:profile` gate: pending and approved members allowed; rejected, inactive and profile-less users redirected.

`test/mc_emcomm_web/live/operation_live/show_test.exs` covers the member operation page (including the attendance control).

The test moduledoc says `:admin` "requires `is_admin`". The implementation is broader: `Scope.admin?/1` also accepts position-derived admin, and the fixture used is only the flag-based `admin_scope_fixture`. Treat `SPEC.md` §3 and `Scope` as authoritative.

`test/mc_emcomm_web/route_policy_test.exs` checks the router itself: a route outside `/app` and `/admin` fails until it is listed there as open, and every gated route must have its tier's pipeline, `live_session` and hook. `state_invariants_test.exs` covers an admin and a member who lose their standing while a page is open.

## Query-layer enforcement for admin-only columns

Some pages are visible to members but contain admin-only data. The inventory detail page (`InventoryLive.Show`, `/app/inventory/:public_id`) is member-reachable. Its sightings carry the visiting account, IP, user agent, client hints, and geolocation, and members must not see these. The rule (SPEC §3, §7.11, §9.1) is that these columns must be gated **in the template and in the query layer**, not hidden with CSS or only in the template.

`McEmcomm.Sightings` implements it with two projections:

- `list_for_asset_member_view/1` uses a compile-time allowlist `@member_view_fields` (`id`, `asset_id`, `submitted_at`, `member_id`, `claimed_responsibility`, `note`, `verified`, operation fields, timestamps). It returns only submitted sightings, as maps, and adds the submitter's `email` and `call_sign`, which are nil unless the linked member is approved at read time. Sensitive columns are never loaded into the member's process memory or socket assigns.
- `list_for_asset_admin_view/1` returns full rows with the visiting user and linked member preloaded, so the admin log names every submitter whatever their status.

The LiveView computes `admin? = Scope.admin?(current_scope)`. It loads the admin projection, the sighting map markers, and the extra table columns only when `admin?` is true. The admin map queries (`list_located_for_asset/2`, `last_seen_on/1`) are admin-only operations.

When adding a new view or MCP tool over sightings or other sensitive data, select the safe projection by default and widen the query only after an explicit `Scope.admin?/1` check. Template-only gating is not sufficient.

## Other consumers of Scope

- **UI affordances.** Layout nav links, the profile page, and the resources page (`members-only documents`) branch on `Scope.admin?/1` or `approved_member?/1`. These are conveniences. The route and query gates are the actual protection.
- **MCP connector.** `McEmcomm.OAuth.Scopes.permitted_for/1` maps the live role to OAuth scopes: admins get all, approved members get `emcomm:member` and `emcomm:operations`, pending members get `emcomm:member`, and everyone else gets nothing. The tool registry re-checks the live role on each `tools/call` with `Scope.admin?` and `Scope.approved_member?` according to each tool's `required_role` (`:admin`, `:member`, or `:pending`, which admits pending and approved members and admins; only the own-profile tools use it), so a token does not outlive a demotion. A scope is an area, not a role: operation-editing tools such as `set_op_tactical_call_sign` use `emcomm:operations`, which members can hold, yet still require the admin role. See [MCP connector](../integrations/mcp-connector.md).
- **Admin-only toggles within shared tools.** For example `list_assets` and `list_catalog` honor `include_inactive` only for admins.

## Extension notes

- Add new route groups to an existing `live_session` whose gate matches, or define a new `live_session` with an explicit `on_mount`. Put authenticated groups behind `require_authenticated_user` in the pipeline as well, and keep `McEmcommWeb.ActiveNet` in the hook list so the header stays live.
- When a new public view reuses an operation, filter on `visibility == :public` and render an explicit subset; do not reuse the member template.
- When adding a feature that acts as a member (RSVP, nets, attendance), check `current_scope.member` status, not just the route gate, because admins can arrive without a profile.
- Do not add a tier by adding a field to the user. Extend `Scope` and keep `admin?/1` and `approved_member?/1` as the only predicates used for decisions.
- For non-LiveView routes use `MemberAuth.require_admin_user/2`. `on_mount` hooks do not apply to them.
