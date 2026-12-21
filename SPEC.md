# mc_emcomm — Technical Specification

`mc_emcomm` is a single Phoenix LiveView application — OTP app `mc_emcomm` / module `McEmcomm` / env prefix `MC_EMCOMM_` — that replaced the Hugo website for Monroe County EmComm (Monroe County, NY ARES/RACES, a 501(c)(3) nonprofit, branded on the site as "Monroe County ARES/RACES") at monroecountyemcomm.org. This document is authoritative and uses RFC 2119 keywords (MUST, SHOULD, MAY, etc.). No personal names appear anywhere; seed data uses fictional analogues.

This revision describes the application **as built** (repository state at 2026-11-30, 99 commits plus the tactical call sign change of §33). The staged build plan of the original specification is complete; §21 records it and the changes that followed. Code comments, migrations, and tests cite this document by section number (§3, §7.x, §8–§14, §16–§21, §28–§33), so every section keeps its number: §1–§22 are the original numbering, later material was added as §23–§33 and the appendices, and new material MUST be added after §33. Supporting sources are listed in Appendix B; the DOM ids, client events, and PubSub messages the test suite treats as a contract are listed in Appendix C.

Where this specification is silent, CONTRIBUTING.md (contributor reference), DEPLOY.md (operator reference), and AGENTS.md (conventions for humans and coding agents) govern; they are cited by section rather than duplicated.

## 1. Overview

`mc_emcomm` runs the online presence and member-management workflow for Monroe County EmComm. It serves three audiences: the general public, who see an informational website; approved members, who use a private portal for training records, operations, equipment tracking, and net logging; and administrators, who manage membership, leadership positions, and catalogs. It consolidated a static website and spreadsheet-based processes into one system, built with Phoenix LiveView and hosted on a DigitalOcean droplet stage behind Cloudflare Tunnel.

Concretely, it is a server-rendered Phoenix LiveView app providing:
1. a public marketing/information site with search and link-preview metadata;
2. an authenticated member portal;
3. an admin console;
4. an asset inventory with QR-driven "sighting" capture;
5. operations with multiple named geofenced locations, attachments, RSVPs, and attendance;
6. a live net logger with location-aware check-ins, a net control role, and automatic check-ins from APRS position reports;
7. training records (capabilities, courses, certifications) with evidence uploads;
8. relational leadership positions that feed the public About page and may grant admin access or new-member notifications;
9. magic-link and password login with optional TOTP two-factor authentication;
10. an interface that is usable with a keyboard and screen reader on desktop and mobile (§23); and
11. an MCP connector through which Claude clients drive the member portal as the signed-in member, behind an in-app OAuth 2.1 authorization server (§28).

## 2. Goals / Non-goals

**Goals.** The app MUST replace all former Hugo pages at content parity; MUST keep all member PII (call signs, addresses, QTH points, emergency contacts) out of public view, with one exception: the names and call signs of approved leadership position holders are published on About (§15); MUST run on a DigitalOcean droplet stage with managed PostgreSQL + PostGIS and a private S3-compatible bucket (DO Spaces); MUST be operable without a pointer and with a screen reader (§23); MUST be usable on a phone (§25); SHOULD minimize third-party dependencies; and SHOULD be discoverable by search engines on its public pages while keeping the sighting page out of every index (§26).

**Non-goals.** No paid membership/billing; no public exposure of member locations or contact data; no offline/downloaded map tiles (prohibited by the OSM tile policy); no background job framework (Oban) — periodic work MUST use a supervised OTP task/GenServer with a timer; no Node.js toolchain (esbuild and Tailwind run from Hex packages, Leaflet is vendored); no LiveView long-polling transport (§24); no third-party OAuth/OIDC *login* (Assent is documented as a possible add-on in CONTRIBUTING.md § Add-ons, not installed) — the app does host its own minimal OAuth 2.1 authorization server, but solely to issue tokens for the MCP connector (§28); no MCP or OAuth framework dependency; no computed quadrants — member location is a point, and county rally points are an admin catalog (§7.21).

## 3. Tiers & permissions matrix

Three tiers exist on a single account: public (anonymous); member (authenticated AND admin-approved, `members.status = approved`); admin. Admin is derived from **two independent sources**, combined in `McEmcomm.Accounts.Scope.admin?/1`: the `users.is_admin` flag (set only by `Accounts.promote_to_admin/1` / `McEmcomm.Release.promote_admin/1`, never castable), OR being an approved member holding a leadership position with `grants_admin = true` (§7.19). Position-derived admin follows the position: it appears on assignment and disappears when the position is vacated, reassigned, or the holder leaves approved status. Administrators are approved members: `Release.promote_admin/1` approves the profile before setting the flag and refuses an account without one, leaving `approved` clears the flag (§4), and a merge that carries the flag over approves the surviving profile (§29). `Scope.admin?/1` itself does not test for a profile, and the gates below admit a flagged account without one. Permissions are read when a page mounts: a status or position change takes effect on an open page at its next load.

| Capability / route | public | member | admin |
|---|---|---|---|
| Home / About / Training / Calendar / Donations | Yes | Yes | Yes |
| Resources: public documents | Yes | Yes | Yes |
| Resources: members-only documents (titles and downloads) | No | Yes | Yes |
| Operations list `/operations` and detail `/operations/:id` | Yes (public-visibility only) | Yes | Yes |
| Operations portal incl. locations, attachments, RSVPs, attendance `/app/operations` | No | Yes | Yes |
| RSVP to an operation (until it ends) | No | Yes | Yes |
| Mark own attendance on an operation | No | Yes | Yes |
| Operations CRUD `/admin/operations` | No | No | Yes |
| Asset sighting page (image + name + form only) `/a/:public_id/s` — any logged-in account, approved or not; anonymous scans are sent to log in | No | Yes | Yes |
| Asset inventory list and detail (submitted sightings) `/app/inventory` | No | Yes | Yes |
| Sighting log with the visit time, IP, and visiting account, sighting map | No | No | Yes |
| Asset CRUD, QR codes `/admin/inventory` | No | No | Yes |
| Net console: start a net, take check-ins, edit check-ins, end a net | No | Yes (any approved member) | Yes |
| Net control role: take / vacate / assign | No | Yes | Yes |
| Past nets | No | Yes | Yes |
| Nearest stations to a place: the net page, the operation page, and the MCP tool (§32) | No | Yes | Yes |
| Own profile, capabilities, courses, certifications, emergency contact | No | Yes (own) | Yes (own) |
| Member directory: approved members' name, call sign, email, license class, positions, and home location, with a map `/app/directory` (§30) | No | Yes | Yes |
| Catalog CRUD (capabilities, courses, certifications, default locations, documents) | No | No | Yes |
| Membership approvals & audit; view emergency contacts | No | No | Yes |
| Leadership positions: catalog, holders, order | No | No | Yes |
| Account settings, password, email change, two-factor enrollment | Own (any authenticated user, sudo mode) | Own | Own |
| LiveDashboard `/dev/dashboard` | No | No | Yes (every environment) |
| MCP connector `/mcp` (§28): member-tier tools, incl. the member directory | No | Yes (scope `emcomm:member`, `emcomm:operations`) | Yes |
| MCP connector: administration tools | No | No | Yes (scope `emcomm:membership` for membership and catalog tools, `emcomm:operations` for operations tools) |
| OAuth consent `/oauth/authorize` | No (log in first) | Own | Own |
| Health endpoints, robots.txt, sitemap.xml | Yes | Yes | Yes |

Route groups MUST be enforced with distinct `live_session` scopes, each with an `on_mount` hook (§8): `:public`, `:sighting`, `:member` (`MemberAuth :require_member` — approved member OR admin), `:admin` (`MemberAuth :require_admin`), `:require_authenticated_user`, `:current_user`, and `:oauth_consent` (`UserAuth :require_authenticated`, §28). The `:sighting` scope requires only a logged-in account (`UserAuth :require_authenticated`), not membership (§9.1). The `/app`, `/admin`, sighting, `/users/settings*`, `/oauth/authorize`, and `/dev/dashboard` scopes additionally pipe through the `require_authenticated_user` plug so an anonymous HTTP request is rejected before the LiveView and the requested path is stored for return after login (GET requests only); the `on_mount` hooks repeat the check for socket navigation and add the membership test. Gate outcomes MUST be: anonymous → `/users/log-in` with "You must log in to access this page."; authenticated without a profile, or pending/rejected/inactive → `/` with "You must be an approved member to access this page."; non-admin on `:admin` → `/` with "You must be an administrator to access this page."

Admin-only columns within a member-visible sighting view MUST be gated in the template AND the query layer, not merely hidden with CSS (§7.11, §9.1). LiveDashboard MUST require admin in every environment because it renders the application environment (§24).

## 4. Membership state machine

States: `pending`, `approved`, `rejected`, `inactive`. Transitions: `pending → approved`; `pending → rejected`; `approved → inactive`; `inactive → approved`; `rejected → pending`. Every other pair MUST return `{:error, :illegal_transition}` and write nothing. All transitions are admin-only (`Members.transition_status/4` takes the acting `%User{}`), and each writes a `membership_audit` row (`actor_user_id`, `from_status`, `to_status`, `reason`, `inserted_at`) in the same transaction. `reason` MUST be present for `→ rejected` and `→ inactive`; it MAY be null otherwise. Every transition into `approved` (first approval and reactivation) MUST email the member (§27); no other transition emails them.

A transition to any status other than `approved` MUST clear the account's `is_admin` flag and delete the member's position assignments in the same transaction, so a deactivated or rejected member never shows as holding a position and position-derived admin access ends with the status. Only approved members may gain positions; removals are allowed for any status as defense in depth (§7.20).

New registrations create the `users` row and a `pending` member profile in one transaction (§9.2). Only `approved` members pass the `:member` on_mount gate; admins pass it regardless of profile. When a new account registers, holders of positions flagged `notify_on_new_member` MUST be emailed (§27); confirmation sends nothing further.

An account merge (§29) is the one other writer of `membership_audit`: performed by the member themselves rather than an admin, it MAY move the surviving profile to `approved` and, when the survivor already has a profile, MUST move the absorbed profile to `inactive` (a survivor without one adopts the other profile with its status unchanged, §29), with audit rows naming the other account; it sends no approval email.

An administrator MAY instead invite a member by email (`Members.invite_member/2`, taking the acting `%User{}`): one transaction creates the `users` row (no password, unconfirmed), a member profile already in `approved`, and a `membership_audit` row recording `pending → approved` with reason "Invited by an administrator". The invitee is emailed an invitation (§27) in place of the approval email, and leadership is not sent the new-member notice. An invitation grants no session: the invitee MUST still confirm the address through a login link (§9.2) before anything is accessible. When the address is the primary address of an account whose profile is `pending`, the invitation MUST instead approve that member through `Members.transition_status/4` (same audit reason): the member keeps the name and call sign they registered with and receives the usual approval email rather than an invitation. Any other address that already has an account (an approved, rejected, or inactive member, an account with no profile, or an additional address (§29) of any account, a pending member's included) MUST be refused with "has already been taken" and write nothing.

## 5. Template baseline and repository layout

The project was bootstrapped from the `geowa4/base-phoenix` template (Appendix A). The template's rename task (`mix mc_emcomm.rename --otp mc_emcomm --module McEmcomm`) ran once and deleted itself; references to it in DEPLOY.md and the historical record are historical and MUST be read as such. The LICENSE is MIT, copyright Monroe County EmComm.

Documentation is split by audience and MUST stay that way:
- `README.md` — the pitch: what the project is, who it serves, and where the detail lives.
- `SPEC.md` (this file) — the technical specification.
- `CONTRIBUTING.md` — Setup, Testing, Database & migrations, Inbound webhooks, MCP connector, Observability & health, Deployment (what a contributor must respect), Configuration, Privacy & retention, Add-ons.
- `DEPLOY.md` — the operator reference: first deploy, custom domain, continuous deployment, MCP connector, runbook (first administrator, resetting two-factor, rotating the database credential).
- `AGENTS.md` — conventions for humans and coding agents plus the managed `usage_rules` block; `CLAUDE.md` and `GEMINI.md` each contain the single line `@AGENTS.md`; CI and `mix prepush` verify both bridges.
- `openwiki/` — a generated evidence index, optional context for agents; never hand-edited (§17, AGENTS.md § OpenWiki).

Toolchain versions are pinned in `mise.toml` (Erlang 29.2, Elixir 1.20.5-otp-29); CI and the Dockerfile MUST use the same majors. The old Hugo site lives at `monroecountyemcomm.org/` in the working tree as its own git repository, gitignored, kept only as a content reference.

## 6. Architecture & contexts

Phoenix ~> 1.8.11; Phoenix LiveView ~> 1.2.9 (colocated hooks in use; colocated CSS is configured but unused); Elixir 1.20.5 / OTP 29.2; Bandit; Ecto SQL + Postgrex with `geo_postgis` types (`McEmcomm.PostgrexTypes`); PostgreSQL 18 with PostGIS and citext.

Contexts (`lib/mc_emcomm/`):
- **Accounts** — users, additional email addresses (`UserEmail`, §29), tokens, magic-link and password login, sudo mode, `is_admin`, TOTP and recovery codes, `Scope`.
- **AccountMerge** — merges the account that holds a claimed email address into the claimant (§29).
- **Members** — profile, QTH point, emergency contact, status state machine and audit, invitations, positions and holders, call-sign search, new-member notification recipients, the member directory (§30), nearest members (§32), deletion cascade.
- **Capabilities / Courses / Certifications** — admin catalogs plus per-member records; certifications carry a prerequisite course and a task-book flag.
- **Assets** — inventory, Crockford `public_id`, image.
- **Sightings** — the three-update-point lifecycle, the visiting account, session binding, member/admin projections, retention scrub.
- **Operations** — operations, named geofenced locations, attachments, GPX routes and waypoint import (§31), RSVPs, attendance, planned tactical call signs (§33), copying, PostGIS geofence matching.
- **Gpx** (`Gpx`, `Gpx.Handler`) — SAX reader for GPX tracks, routes, and waypoints (§31); the only caller of `saxy`.
- **TacticalCallSign** — the normalization and validation of tactical call signs shared by Operations and Net (§33).
- **Locations** — the admin catalog of default (rally-point) locations.
- **Net** — sessions, check-ins with location snapshots, net control, leave/return, PubSub, APRS check-ins and filter inputs, tactical call signs, nearest stations (§32).
- **Aprs** (`Client`, `Filter`, `Packet`) — one receive-only APRS-IS connection.
- **Content** — resources documents; public pages render fixed copy.
- **Storage** (`Storage`, `Storage.Client` behaviour, `Storage.S3`) — presigned access to the S3-compatible bucket (DigitalOcean Spaces).
- **Inbound** — Resend webhook dedupe and a no-op extension point.
- **OAuth** (`OAuth`, `Scopes`, `PKCE`, `Clients`, `AuthorizationCodes`, `Tokens`, `AuthorizationRequest`) — the minimal OAuth 2.1 authorization server behind the MCP connector (§28).
- **MCP** (`Protocol`, `Schema`, `Schemas`, `Context`, `Cursor`, `Tool`, `Tools.Registry`, `Tools.*`, `RateLimiter`) — the MCP 2026-07-28 protocol layer and the tool catalog (§28).
- **Health.Probe**, **RetentionScrubber**, **Release**, **PromEx** (with `PromEx.MCPPlugin`).

Supervision tree (`McEmcomm.Application`, `:one_for_one`), in order: `PromEx`, `McEmcommWeb.Telemetry`, `Repo`, `DNSCluster`, `Phoenix.PubSub` (`McEmcomm.PubSub`), `Task.Supervisor` (`McEmcomm.TaskSupervisor`), `MCP.RateLimiter` (owns the connector's `:ets` counters), then three conditionally started singletons — `Health.Probe` (`:start_health_probe`), `RetentionScrubber` (`:start_retention_scrubber`), `Aprs.Client` (`:start_aprs_client`), all `false` in test with documented reasons — then `McEmcommWeb.Endpoint` and a second private Bandit listener serving `McEmcommWeb.MetricsEndpoint` on `:metrics_port`. OpenTelemetry handlers for Phoenix (with LiveView), Bandit, and Ecto are attached before the tree starts.

Web layer (`lib/mc_emcomm_web/`): router with the pipelines in §8; `UserAuth` (phx.gen.auth plus the pending-two-factor layer), `MemberAuth` (member/admin on_mount hooks and the `require_admin_user` plug), `ActiveNet` (keeps `@active_net` current in every live_session); plugs `ContentSecurityPolicy`, `RecordSighting`, `CacheRawBody`, `TraceContext`, `VerifyResendSignature`, and for the connector `MCPEnabled`, `MCPCors`, `MCPRateLimit`, `MCPAuth`, `MCPBodyParser`; `MCP.Transport` (the Streamable HTTP plug at `/mcp`); controllers for the home page, health, SEO files, sessions, the webhook, and OAuth (`OAuthController`); `OAuthLive.Consent`; components `CoreComponents`, `Layouts`, `MapComponents`; helpers `MapHelpers`, `ParamHelpers`; and the LiveViews of §9. Client code is `assets/js/app.js` plus hooks `LeafletMap`, `LeafletPicker`, `Modal`, `SightingClient`, `ThemeToggle`, the `S3` uploader, and three colocated hooks declared inline in templates: `.CopyIcs` (calendar), `.ResetOnSave` (net check-in form), `.SortableRows` (position drag reordering).

## 7. Data model

All tables carry `id` (bigserial), `inserted_at`, `updated_at` (`utc_datetime`) unless noted. Enums are stored as `:string` with `Ecto.Enum` (Elixir-side only). The first migration MUST enable `citext` and `postgis`. Point columns are `geography(Point,4326)`; `members.qth_point`, `operation_locations.point`, and `sightings.point` MUST have a GiST index (`net_checkins.location_point` and `default_locations.point` do not — they are never searched spatially). Fields set programmatically MUST NOT appear in `cast/3`: `users.is_admin`, the TOTP columns, `net_sessions.net_control_member_id`, `net_checkins.aprs_call_sign` and its location snapshot on update, `sightings.verified`, `oauth_clients.client_id` and `hashed_secret`, every column of `oauth_authorization_codes` and `oauth_tokens`, `sightings.user_id`, and every foreign key of `operation_rsvps`, `operation_tactical_call_signs`, `operation_routes`, and `users_emails`. Older changesets do cast ids a context resolves (`Sighting.submit_changeset`, `NetCheckin.changeset`, `NetSession.changeset`, `Member.registration_changeset`, `MembershipAudit`, the `member_*` join schemas, `Operation`, `OperationLocation`, `OperationAttachment`, `OperationAttendance`); there the context MUST overwrite or allow-list caller input before casting (`Sightings.submit/3` keeps only `call_sign`, `note`, `claimed_responsibility`; `Net.check_in/2` overwrites `net_session_id`, `member_id`, `recorded_at`, and the location snapshot). New schemas MUST NOT cast such ids. Members MUST NOT be able to set `member_courses.verified` or `member_certifications.verified`: only the admin `verify_changeset` casts them.

### 7.1 `users`, `users_tokens`, `users_recovery_codes`

| Column | Type | Constraints |
|---|---|---|
| `email` | citext | unique, not null; ≤ 160 chars; format `^[^@,;\s]+@[^@,;\s]+$` |
| `hashed_password` | string | nullable (magic-link-only accounts); Argon2id |
| `confirmed_at` | utc_datetime | nullable |
| `is_admin` | boolean | not null, default `false`; no cast path |
| `totp_secret` | binary | nullable; redacted; set only on confirmed enrollment |
| `totp_confirmed_at` | utc_datetime | nullable; non-null means TOTP is on |
| `totp_last_used_at` | utc_datetime | nullable; replay guard |
| `deactivated_at` | utc_datetime | nullable; set when the account was merged into another (§29); no cast path |
| `merged_into_id` | FK → users (nilify_all) | nullable; the surviving account; no cast path |

`users_tokens`: `user_id` (FK, delete_all), `token` binary, `context` string (`session`, `login`, `change:<email>`, `add_email`), `sent_to`, `authenticated_at`, `inserted_at` only; unique `(context, token)`; index `user_id`. Session tokens are 32 random bytes stored raw (the cookie is signed), valid 14 days; magic-link tokens are SHA-256-hashed, valid 15 minutes, and require `sent_to` to be one of the user's current addresses, primary or additional (§7.29); email-change tokens are valid 7 days; add-email tokens are valid 24 hours. Session and magic-link lookups MUST exclude deactivated users.

`users_recovery_codes`: `user_id` (FK, delete_all), `hashed_code` binary (SHA-256, redacted), `used_at` (non-null means spent), `inserted_at` only; unique `(user_id, hashed_code)`. Eight codes per batch, 80 bits each, formatted `xxxx-xxxx-xxxx-xxxx` in lowercase base32 without ambiguous characters.

### 7.2 `members`

| Column | Type | Constraints |
|---|---|---|
| `user_id` | FK → users (delete_all) | not null, unique |
| `call_sign` | citext | nullable; trimmed and upcased; ≤ 16 chars; unique partial (`members_call_sign_index`, where not null) |
| `name` | string | not null |
| `qth_address` | text | nullable |
| `qth_point` | geography(Point,4326) | nullable; member-set by map click or typed coordinates |
| `license_class` | enum `technician\|general\|amateur_extra\|advanced\|novice` | nullable |
| `status` | enum `pending\|approved\|rejected\|inactive` | not null, default `pending` |
| `emergency_contact_name` | string | nullable; ≤ 160 |
| `emergency_contact_phone` | string | nullable; ≤ 32; MUST match `^\+?(?=.*[0-9])[0-9 ().-]+$` |
| `emergency_contact_relation` | string | nullable; ≤ 80 |

Indexes: unique `user_id`; unique partial `call_sign`; GiST `qth_point`; btree `status`; partial btree `(name, id)` where `status = 'approved'` (`members_directory_name_index`, the directory's name order, §30). There is **no `role` column**; leadership is relational (§7.19–§7.20). The emergency contact is optional as a whole, but once any of its three fields is present the name and phone MUST be required; blank and whitespace-only values MUST be stored as null.

### 7.3 `membership_audit`

| Column | Type | Constraints |
|---|---|---|
| `member_id` | FK → members (delete_all) | not null |
| `actor_user_id` | FK → users (**on_delete nothing**) | not null |
| `from_status` / `to_status` | string | not null |
| `reason` | text | required when `to_status` ∈ {`rejected`, `inactive`}; else nullable |
| `inserted_at` | utc_datetime_usec | not null, default `now()` (no `updated_at`) |

Index: `member_id`. `actor_user_id` is `nothing` so deleting a member never orphans audit rows they wrote about others.

### 7.4 `capabilities` (admin catalog)

`name` citext not null unique; `code` string nullable; `description` text nullable (shown under the name on the profile); `active` boolean not null default `true`.

### 7.5 `member_capabilities`

`member_id`, `capability_id` (both FK, delete_all, not null); `notes` text. Unique `(member_id, capability_id)`.

### 7.6 `courses` (admin catalog)

Same shape as `capabilities` (`code` e.g. `IS-100`, `AUXCOMM`).

### 7.7 `member_courses`

`member_id`, `course_id` (FK, delete_all); `completed_on` date; `evidence_key` / `evidence_filename` / `evidence_content_type` (Spaces object); `verified` boolean not null default `false`, admin-set through a separate `verify_changeset`. Unique `(member_id, course_id)`.

### 7.8 `certifications` (admin catalog)

`name` citext not null unique; `code` (e.g. `AUXC`, `COML`, `COMT`); `description`; `prerequisite_course_id` FK → courses (**nilify_all**, indexed); `requires_task_book` boolean not null default `true`; `active` boolean not null default `true`.

### 7.9 `member_certifications`

`member_id`, `certification_id` (FK, delete_all); `issued_on`, `expires_on` dates; `task_book_key` / `_filename` / `_content_type` (completed Position Task Book); `certificate_key` / `_filename` / `_content_type` (credential); `verified` (admin-set via `verify_changeset`); `notes`. Unique `(member_id, certification_id)`.

### 7.10 `assets`

`public_id` char(6) not null unique — six Crockford base32 characters (`0-9A-HJKMNP-TV-Z`, no I/L/O/U), generated in up to ten attempts to avoid a collision and validated by `^[0-9A-HJKMNP-TV-Z]{6}$`; `name` not null; `description`; `image_key` / `image_filename` / `image_content_type`; `active` boolean not null default `true`.

### 7.11 `sightings`

Lifecycle fields are grouped by the update point that writes them (§9.1).

**Identity and visit (update point 0, HTTP mount)** — `asset_id` FK → assets (delete_all) not null; `user_id` FK → users (nilify_all), the logged-in account that scanned the code, set by `Sightings.record_visit/2` and never cast (null only on rows that predate the login requirement or whose account was deleted); `session_token` string not null (24 random bytes, url-safe base64, stored in the plug session); `visited_at` utc_datetime_usec not null; `remote_ip` inet (`EctoNetwork.INET`); `user_agent` text; `sec_ch_ua`; `sec_ch_ua_platform`; `sec_ch_ua_mobile`; `accept_language`; `referer` text. The user agent and client hints are stored raw and MUST NOT be parsed: there are no derived browser/OS/device columns and no user-agent parsing dependency.

**Client environment (update point 1, socket connect)** — `connected_at`; `timezone`; `screen_w`; `screen_h` (integers); `device_pixel_ratio` float; `languages` `{array, string}`; `connection_type`; `touch` boolean.

**Geolocation (update point 1, after permission)** — `located_at`; `point` geography; `accuracy`, `altitude`, `heading`, `speed` floats; `geo_denied` boolean not null default `false`.

**Submission (update point 2, form submit)** — `submitted_at`; `call_sign` citext (trimmed, upcased); `member_id` FK → members (nilify_all); `claimed_responsibility` boolean not null default `false`; `note` text; `verified` boolean not null default `false` (admin-only, written through `Sightings.verify/2`); `operation_id` FK → operations (nilify_all); `operation_location_id` FK → operation_locations (nilify_all).

**Retention** — `scrubbed_at` utc_datetime_usec nullable.

Indexes: `asset_id`; `user_id`; `member_id`; `operation_id`; `session_token`; `visited_at`; GiST `point`. Columns in the first three groups are admin-only in every query and view: `Sightings.list_for_asset_member_view/1` MUST select only the submission group (plus ids and timestamps) and only rows with a non-null `submitted_at`; `list_for_asset_admin_view/1` returns whole rows with the visiting `user` and linked `member` preloaded. A submitter MUST NOT be able to set `verified`, `member_id`, `operation_id`, or `operation_location_id` (`submit/3` allow-lists `call_sign`, `note`, `claimed_responsibility`).

### 7.12 `operations`

`title` not null; `description`; `starts_at`, `ends_at` utc_datetime not null with check `ends_at_after_starts_at`; `visibility` enum `public|members` not null default `members`; `created_by_id` FK → users (on_delete nothing) not null. Indexes: `starts_at`, `visibility`.

### 7.13 `operation_locations`

`operation_id` FK (delete_all) not null; `name` not null (defaults to `"Primary Site"` when the operation is created with exactly one unnamed location); `point` geography **not null**; `geofence_radius_m` integer not null default `500`, MUST be > 0 (changeset only, no check constraint); `notes`; `position` integer not null default `0` (preload order). Indexes: `operation_id`; GiST `point`; unique `(operation_id, name)`.

### 7.14 `operation_attachments`

`operation_id` FK (delete_all) not null; `key`, `filename`, `content_type` not null; `description` text **not null** with check `description_not_empty` (`length(btrim(description)) > 0`); `uploaded_by_id` FK → users (on_delete nothing) not null. Index `operation_id`.

### 7.15 `operation_attendance`

`operation_id` FK (delete_all); `member_id` FK → members (delete_all); `source` enum `manual|asset_checkin|admin` not null; `sighting_id` FK → sightings (nilify_all), set when `source = asset_checkin`; `recorded_at` utc_datetime_usec not null. Unique `(operation_id, member_id)`; `record_attendance/4` upserts with `on_conflict: :nothing`, so repeat scans and repeat clicks are no-ops.

### 7.16 `net_sessions`

| Column | Type | Constraints |
|---|---|---|
| `started_by_member_id` | FK → members (**on_delete nothing**) | not null; blocks member deletion (§20) |
| `net_control_member_id` | FK → members (nilify_all) | nullable; display-only role, never cast |
| `operation_id` | FK → operations (nilify_all) | nullable |
| `name` | string | required by the changeset; defaults to the start date `YYYY-MM-DD` |
| `aprs_keyword` | citext | not null; single word, 2–32 chars, no spaces |
| `started_at` | utc_datetime | not null |
| `ended_at` | utc_datetime | nullable; null means on the air |
| `notes` | text | nullable |

Indexes: `started_at`; `operation_id`; unique partial `aprs_keyword` where `ended_at IS NULL` (`net_sessions_active_aprs_keyword_index`, message "is already used by an active net") so an APRS packet routes unambiguously; ended nets may reuse keywords.

### 7.17 `net_checkins`

| Column | Type | Constraints |
|---|---|---|
| `net_session_id` | FK → net_sessions (delete_all) | not null |
| `call_sign` | citext | not null; trimmed, upcased |
| `tactical_call_sign` | citext | nullable; ≤ 32 chars, trimmed, inner whitespace collapsed, blank stored as null, kept as typed; the name the station goes by on this net (§33), a snapshot like the location |
| `aprs_call_sign` | citext | nullable; full station id with SSID (`K4GWA-4`); non-null marks the station APRS-tracked |
| `member_id` | FK → members (nilify_all) | nullable; matched by call sign |
| `location_name` | string | nullable; snapshot label (`QTH`, `APRS`, or a catalog/operation location name) |
| `location_point` | geography | nullable; snapshot copy, never a reference |
| `notes` | text | nullable |
| `recorded_at` | utc_datetime_usec | not null |
| `ended_at` | utc_datetime_usec | nullable; each stint on the net is its own row |
| `idempotency_key` | string | nullable; 1–128 chars; a client-chosen retry key for MCP check-ins (§28) |

Indexes: `net_session_id`; `member_id`; partial `(net_session_id, call_sign)` where `ended_at IS NULL` (the open-check-in lookup made for every APRS packet); unique partial `(net_session_id, idempotency_key)` where `idempotency_key IS NOT NULL` (`net_checkins_idempotency_key_index`, message "was already used on this net"). `tactical_call_sign` is deliberately unindexed: it is only looked up within one net. `Net.check_in/2` answers a repeated key with the row the first call created and broadcasts nothing.

### 7.18 `documents` (Resources)

`title`, `key`, `filename`, `content_type` not null; `members_only` boolean not null default `true`; `active` boolean not null default `true`; `position` integer not null default `0`.

### 7.19 `positions` (leadership catalog)

`name` string not null unique; `sort_order` integer not null unique with check `sort_order_positive` (`> 0`); `grants_admin` boolean not null default `false`; `notify_on_new_member` boolean not null default `false`. The table ships **empty** in production — admins manage it at `/admin/positions`; dev seeds create the nine-seat catalog (§19).

### 7.20 `member_positions`

`member_id` FK → members (delete_all); `position_id` FK → positions (delete_all). **Unique index on `position_id` alone** — every position is single-holder as a database fact; assigning a held position is a takeover performed in the same transaction. Index `member_id`. A member MAY hold several positions.

### 7.21 `default_locations`

`name` citext not null unique; `point` geography not null; `position` integer not null default `0`. The admin catalog of named rally points offered as a net check-in location and used as APRS filter centers (§14).

### 7.22 `webhook_events`

`svix_id` string not null unique; `event_type` string; `inserted_at` only. Only the delivery id and event type are persisted, never email content.

### 7.23 Referential integrity summary

`on_delete: :delete_all` — users_tokens, users_recovery_codes, users_emails, oauth_authorization_codes.user_id, oauth_tokens.user_id, members.user_id, member_positions (both), membership_audit.member_id, member_capabilities/member_courses/member_certifications (both sides), operation_locations, sightings.asset_id, operation_attachments.operation_id, operation_attendance (both), operation_rsvps (both), operation_routes.{operation_id, attachment_id}, operation_tactical_call_signs (both), net_checkins.net_session_id. `nilify_all` — users.merged_into_id, certifications.prerequisite_course_id, sightings.{user_id, member_id, operation_id, operation_location_id}, operation_attendance.sighting_id, net_sessions.{net_control_member_id, operation_id}, net_checkins.member_id. `nothing` — membership_audit.actor_user_id, operations.created_by_id, operation_attachments.uploaded_by_id, net_sessions.started_by_member_id.

### 7.24 Migration history

The app was not live when the whole pre-launch history was collapsed (2026-12-20) into one baseline, `20260831000000_create_initial_schema`, that creates the schema in its final shape with every index built in-transaction; it is the only migration. Databases created before the collapse are not upgraded in place: recreate them (development: `mix podman.down`, `mix podman.up`, `mix ecto.setup`; stage: DEPLOY.md § Runbook). From here on every change MUST follow the expand-contract rules in CONTRIBUTING.md § Database & migrations (deploys migrate before the restart, so the old release runs against the new schema; concurrent indexes outside a transaction; `NOT VALID` then `VALIDATE` for check constraints; migrations run in production only via `McEmcomm.Release.migrate/0`).

### 7.25 `oauth_clients`

| Column | Type | Constraints |
|---|---|---|
| `client_id` | string | not null, unique; 32 random bytes, URL-safe base64; never cast |
| `hashed_secret` | binary | nullable (public clients); SHA-256 of the secret; redacted; never cast |
| `client_name` | string | nullable; ≤ 160 |
| `redirect_uris` | {array, string} | not null; 1–10 entries; each MUST pass the registration allowlist (§28) |
| `token_endpoint_auth_method` | string | not null; `none`, `client_secret_post`, or `client_secret_basic` (the default when registration omits it) |
| `grant_types` | {array, string} | not null; ⊆ {`authorization_code`, `refresh_token`} |
| `response_types` | {array, string} | not null; ⊆ {`code`} |
| `application_type` | string | nullable; `web` or `native` |

`inserted_at` and `updated_at`. Rows are created only by `POST /oauth/register` (RFC 7591). The optional static client (`MC_EMCOMM_MCP_STATIC_CLIENT_ID`/`_SECRET`) is built from configuration and has no row, which is why codes and tokens reference clients by `client_id` string rather than by foreign key.

### 7.26 `oauth_authorization_codes`

| Column | Type | Constraints |
|---|---|---|
| `hashed_code` | binary | not null, unique; SHA-256 of the raw code; redacted |
| `client_id` | string | not null |
| `user_id` | FK → users (delete_all) | not null |
| `redirect_uri` | string | not null; the exact URI the code may be redeemed with |
| `code_challenge` | string | not null; PKCE S256 challenge |
| `resource` | string | not null; the RFC 8707 resource (always `MC_EMCOMM_MCP_RESOURCE_URL`) |
| `scopes` | {array, string} | not null; the scopes actually granted |
| `expires_at` | utc_datetime | not null; issuance + `MC_EMCOMM_MCP_AUTH_CODE_TTL` (60 s) |
| `used_at` | utc_datetime | nullable; non-null means spent |

`inserted_at` only. Index `user_id`. Redemption runs `FOR UPDATE` so a code is spent exactly once.

### 7.27 `oauth_tokens`

| Column | Type | Constraints |
|---|---|---|
| `hashed_token` | binary | not null, unique; SHA-256 of the raw token; redacted |
| `kind` | enum `access\|refresh` | not null |
| `client_id` | string | not null |
| `user_id` | FK → users (delete_all) | not null |
| `scopes` | {array, string} | not null |
| `audience` | string | not null; `/mcp` accepts a token only when this equals `MC_EMCOMM_MCP_RESOURCE_URL` byte for byte |
| `family_id` | uuid | not null; shared by every token descended from one authorization |
| `expires_at` | utc_datetime | not null; 900 s for access, 30 days for refresh (configurable) |
| `revoked_at` | utc_datetime | nullable |

`inserted_at` only. Indexes: `family_id`, `user_id`. Refreshing revokes the presented refresh token and issues a new pair in the same family; presenting a refresh token that is already revoked revokes the whole family (reuse detection). Raw tokens, codes, and secrets are returned to the client once and never stored or logged.

### 7.28 `operation_rsvps`

A member's intent to attend, distinct from §7.15 attendance (who actually showed up, RSVP or not). `operation_id` FK (delete_all) not null; `member_id` FK → members (delete_all) not null; `response` enum `yes|maybe|no` not null; `note` (validated ≤ 500 chars, trimmed, blank stored as null; the column is `varchar(255)`, narrower than the validation, §22); `responded_at` utc_datetime_usec not null (refreshed on every change). Unique `(operation_id, member_id)`; index `member_id`. `Operations.rsvp/3` upserts with `on_conflict: {:replace, ...}`, so a member has exactly one row per operation and re-replying changes it; it refuses with `{:error, :operation_ended}` once `ends_at` has passed. `operation_id`, `member_id`, and `responded_at` are never cast. `list_rsvps/1` orders going, maybe, no, then by member name; `rsvp_counts/1` reports all three counts.

### 7.29 `users_emails`

Additional addresses a user has proven they own, beside the primary `users.email`. `user_id` FK (delete_all) not null, never cast; `email` citext not null, trimmed, ≤ 160 chars, same format rule as `users.email` (`^[^@,;\s]+@[^@,;\s]+$`). Unique `email`; index `user_id`. A row exists only once the address is confirmed: a pending address lives in its `add_email` token. An address MUST be unique across `users.email` and `users_emails.email` together; the two unique indexes cover each table and the changesets cover the other (`User.email_changeset/3` refuses an address found in `users_emails` with "has already been taken", which covers email change and invitations; registration looks the address up first and never reports it, §9.2).

### 7.30 `operation_routes`

A line drawn on an operation's map, read from a GPX attachment (§31). `operation_id` FK (delete_all) not null; `attachment_id` FK → operation_attachments (delete_all) not null, so a route goes when its file is deleted; `name` not null (≤ 255); `position` integer not null default `0` (preload order, then `id`); `path` `geography(MultiLineString,4326)` not null, simplified on import; `length_m` float not null default `0`, the length of the line as uploaded. Indexes: `operation_id`; `attachment_id`. No field is cast from user input.

### 7.31 `operation_tactical_call_signs`

The tactical call sign planned for a member on an operation (§33). `operation_id` FK (delete_all) not null; `member_id` FK → members (delete_all) not null; `tactical_call_sign` citext not null (≤ 32 chars, trimmed, inner whitespace collapsed, kept as typed). Unique `(operation_id, member_id)`: a member has one per operation. Unique `(operation_id, tactical_call_sign)` (`operation_tactical_call_signs_sign_index`, message "is already assigned on this operation"): a tactical call sign names one member per operation, compared without regard to case. Index `member_id`. `operation_id` and `member_id` are never cast. Account merge moves the rows as it moves RSVPs (§29): where both profiles have one for an operation, the survivor's stands.

## 8. Routes & live_sessions

Pipelines: `:browser` (accepts html, session, live flash, root layout, CSRF, secure browser headers, `ContentSecurityPolicy`, `cache-control: no-store`, `fetch_current_scope_for_user`); `:sighting` (`x-robots-tag: noindex, nofollow`, then `require_authenticated_user`, then `RecordSighting`); `:resend_webhook` (json + `VerifyResendSignature`); `:mcp_api` (`MCPEnabled`, `MCPCors`, per-IP `MCPRateLimit`; no session, no CSRF, no `:accepts`); `:mcp_auth` (`MCPAuth` bearer authentication, then per-token `MCPRateLimit`); `:dev_browser` (dev build only, no CSP, for the Swoosh mailbox); the generator's `:api` pipeline (accepts json) is still defined but no scope uses it. Every `live_session` ends with `McEmcommWeb.ActiveNet` so `@active_net` exists everywhere.

| Path | Kind | Pipeline(s) | live_session / on_mount | Module | Tier |
|---|---|---|---|---|---|
| `/` | GET | browser | — (controller) | `PageController :home` | public |
| `/about`, `/training`, `/resources`, `/calendar`, `/donations` | live | browser | `:public` — `mount_current_scope` | `PublicLive.*` | public |
| `/operations`, `/operations/:id` | live | browser | `:public` | `OperationLive.PublicIndex`, `PublicShow` | public (public visibility only) |
| `/a/:public_id/s` | live | browser, sighting | `:sighting` — `require_authenticated` | `SightingLive.Show` | any logged-in account, noindex |
| `/app` | live | browser, require_authenticated_user | `:member` — `MemberAuth :require_member` | `AppLive.Dashboard` | member/admin |
| `/app/profile` | live | idem | `:member` | `AppLive.Profile` | member/admin |
| `/app/directory` | live | idem | `:member` | `AppLive.Directory` | member/admin |
| `/app/operations`, `/app/operations/:id` | live | idem | `:member` | `OperationLive.Index`, `Show` | member/admin |
| `/app/inventory`, `/app/inventory/:public_id` | live | idem | `:member` | `InventoryLive.Index`, `Show` | member/admin (admin sees more) |
| `/app/net`, `/app/net/:id` | live | idem | `:member` | `NetLive.Console`, `Show` | member/admin |
| `/admin` | live | browser, require_authenticated_user | `:admin` — `MemberAuth :require_admin` | `AdminLive.Dashboard` | admin |
| `/admin/members` | live | idem | `:admin` | `AdminLive.MemberIndex` | admin |
| `/admin/positions` | live | idem | `:admin` | `AdminLive.PositionIndex` | admin |
| `/admin/operations`, `/admin/operations/new`, `/admin/operations/:id/edit`, `/admin/operations/:id/copy` | live | idem | `:admin` | `AdminLive.OperationIndex` (`:index`, `:new`, `:edit`, `:copy`) | admin |
| `/admin/inventory` | live | idem | `:admin` | `AdminLive.InventoryIndex` | admin |
| `/admin/capabilities`, `/admin/courses`, `/admin/certifications` | live | idem | `:admin` | `AdminLive.CapabilityIndex`, `CourseIndex`, `CertificationIndex` | admin |
| `/admin/locations` | live | idem | `:admin` | `AdminLive.DefaultLocationIndex` | admin |
| `/admin/documents` | live | idem | `:admin` | `AdminLive.DocumentIndex` | admin |
| `/users/settings`, `/users/settings/confirm-email/:token`, `/users/settings/two-factor` | live | browser, require_authenticated_user | `:require_authenticated_user` — `require_authenticated` (+ module-level `require_sudo_mode`) | `UserLive.Settings`, `TwoFactor` | authenticated, sudo |
| `/users/settings/emails/:token` | live | browser, require_authenticated_user | `:require_authenticated_user` — `require_authenticated` (no sudo: the link is bound to the account that asked for it) | `UserLive.EmailClaim` | authenticated |
| `/users/update-password` | POST | browser, require_authenticated_user | — | `UserSessionController :update_password` | authenticated, sudo |
| `/users/register`, `/users/log-in`, `/users/log-in/:token`, `/users/two-factor` | live | browser | `:current_user` — `mount_current_scope` | `UserLive.Registration`, `Login`, `Confirmation`, `TwoFactorChallenge` | anonymous / pending-2FA |
| `/users/log-in`, `/users/two-factor` | POST | browser | — | `UserSessionController :create`, `:verify_two_factor` | anyone / pending-2FA |
| `/users/log-out` | DELETE | browser | — | `UserSessionController :delete` | anyone |
| `/robots.txt`, `/sitemap.xml` | GET | none | — | `SeoController` | public, `cache-control: public, max-age=3600` |
| `/healthz/live`, `/healthz/ready`, `/healthz/version` | GET | none | — | `HealthController` | public, `no-store` |
| `/webhooks/resend` | POST | resend_webhook | — | `WebhookController :resend` | signature-gated |
| `/mcp` | POST | mcp_api, mcp_auth | — (plug) | `MCP.Transport` | bearer token (§28) |
| `/mcp` | GET, DELETE | mcp_api | — | `MCP.Transport` | always 405 |
| `/mcp`, `/oauth/register`, `/oauth/token`, `/oauth/revoke`, both `.well-known` documents | OPTIONS | mcp_api | — | CORS preflight (204) | public |
| `/.well-known/oauth-protected-resource`, `/.well-known/oauth-protected-resource/mcp` | GET | mcp_api | — | `OAuthController :protected_resource_metadata` | public, `public, max-age=300` |
| `/.well-known/oauth-authorization-server` | GET | mcp_api | — | `OAuthController :authorization_server_metadata` | public, `public, max-age=300` |
| `/oauth/register` | POST | mcp_api | — | `OAuthController :register` | public (RFC 7591) |
| `/oauth/token`, `/oauth/revoke` | POST | mcp_api | — | `OAuthController :token`, `:revoke` | client-authenticated, `no-store` |
| `/oauth/authorize` | live | browser, require_authenticated_user | `:oauth_consent` — `require_authenticated` | `OAuthLive.Consent` | authenticated (any tier; only approved members and admins can approve) |
| `/dev/dashboard` | live_dashboard | browser, require_authenticated_user, require_admin_user | its own | `Phoenix.LiveDashboard` (nonce-aware) | admin, every environment |
| `/dev/mailbox` | forward | dev_browser | — | `Plug.Swoosh.MailboxPreview` | dev build only |

## 9. LiveViews & UX flows

### 9.1 Sighting-first QR flow (three update points)

The QR SVG (eqrcode, rendered through `raw/1` from server-built strings only) MUST encode a sighting URL, never a plain asset page: `{MC_EMCOMM_QR_BASE_URL}/a/{public_id}/s`. `MC_EMCOMM_QR_BASE_URL` is the canonical public origin with no trailing slash and MUST equal `PHX_HOST`'s origin (DEPLOY.md § Custom domain).

**Login is required.** The sighting page MUST be reachable only by a logged-in account, so that every sighting records who made it; membership is not required. An anonymous scan MUST write nothing: `require_authenticated_user` stores the path, redirects to `/users/log-in`, and the visit is recorded when the visitor returns after logging in (including through the two-factor challenge). The `x-robots-tag` header is set before that redirect.

**Update point 0 — HTTP mount (`Plugs.RecordSighting`, after authentication and before the LiveView).** A sighting row MUST be created from the disconnected conn so the visit is recorded even if the WebSocket never connects. Captured: the logged-in `user_id`, `remote_ip` (read `CF-Connecting-IP` first, trusted only from a loopback peer, i.e. `cloudflared` on the host; fall back to the first `X-Forwarded-For` address, then `conn.remote_ip`), raw `user_agent`, the three `sec-ch-ua*` client hints, `accept_language`, `referer`, and a fresh `session_token`; `visited_at` is set. The plug MUST write **nothing** for an unknown `public_id` or for a deactivated asset; in those cases it MUST also clear any `sighting_id` / `sighting_session_token` left in the session by an earlier scan. There is no user-agent crawler detection: a crawler has no session, so it never gets past the login redirect. The sighting id and token are stored in the plug session so both LiveView mounts find the same row.

**Update point 1 — socket connect (`SightingClient` hook).** Pushes `client_env` with `timezone` (`Intl.DateTimeFormat().resolvedOptions().timeZone`), `screen_w`/`screen_h`, `device_pixel_ratio`, `languages`, `connection_type` (if `navigator.connection`), and `touch`; the row is UPDATED and `connected_at` set. The hook then requests Geolocation (`enableHighAccuracy`, 10 s timeout); on grant it pushes `geolocation` with `lat`/`lng`/`accuracy`/`altitude`/`heading`/`speed` and the row is UPDATED with `point` and `located_at`; on deny, or when the API is absent, it pushes `geolocation_denied` and `geo_denied = true`.

**Update point 2 — form submit.** `call_sign` (required; prefilled from the logged-in member's call sign), optional `note`, `claimed_responsibility`. The row is UPDATED with `submitted_at`, `member_id` (the logged-in account's member profile, null when it has none), and the geofence-matched `operation_id`/`operation_location_id` when the sighting has a point (§10). If the linked member is approved and an operation matched, an `operation_attendance` row with `source = asset_checkin` and the `sighting_id` MUST be created. The typed call sign is display text only and MUST NOT select a member: typing another member's call sign credits nobody.

The LiveView MUST accept only the sighting that this session's scan of **this** asset by **this** account created: `Sightings.get_for_session/4` matches the asset id and the user id and compares the token in constant time; an unknown or deactivated asset flashes "That asset couldn't be found." and redirects home; a missing sighting flashes "Something went wrong recording your visit. Please rescan the QR code." and redirects home. The page MUST render ONLY the asset image, the asset name and description, and the sighting form (`#sighting-form`; or a `role="status"` "Thanks — this sighting has been recorded." in `#sighting-submitted` once submitted), plus the invisible hook element `#sighting-client`; it sets `noindex`. Recent sightings, the sighting log, maps, and all metadata are members/admin-only at `/app/inventory/:public_id`; the visit time, IP, and visiting account in the sighting log, and the sighting map, are admin-only.

### 9.2 Registration, login, confirmation, account

- **Registration** (`/users/register`, `#registration_form`): email, name, optional call sign; live validation of presence and format; for a new address, creates the user (no password, unconfirmed) and a `pending` member in one transaction and sends confirmation instructions; redirects to `/users/log-in` with "An email was sent to …". Registration MUST NOT reveal whether an address is in use: a taken address gets the same redirect and message, its holder is mailed a login link, and nothing is created or sent to leadership. For the same reason a call sign another profile holds is silently left off the new profile instead of being reported. A logged-in visitor is redirected to `/`.
- **Login** (`/users/log-in`): any of a user's addresses, primary or additional (§29), logs them in — the magic link is mailed to the address that was typed and the password form accepts either. A magic-link form (`#login_form_magic`) whose response is identical for known and unknown emails, and a password form (`#login_form_password`) that posts to the session controller from one of two submit buttons, "Log in and stay logged in" (sends `user[remember_me]=true`) and "Log in only this time". Every password input renders a client-side show/hide toggle (`#<input id>-toggle`, `aria-pressed`, `aria-controls`) that never round-trips to the server. Invalid credentials flash "Invalid email or password" without disclosing whether the address exists. In dev, when the mailer is `Swoosh.Adapters.Local`, `#local-mail-notice` links to `/dev/mailbox`. For an already-logged-in user the page enters re-authentication mode ("You need to reauthenticate"), hides Register, and prefills the email.
- **Confirmation** (`/users/log-in/:token`): an unconfirmed user sees "Confirm and stay logged in" (`#confirmation_form`); confirming sets `confirmed_at` and mints a session; the new-member notification (§27) was already sent at registration, so confirmation does not send another. A confirmed user sees the plain login form ("Keep me logged in on this device"). Tokens are single-use; opening a spent or invalid link flashes "Magic link is invalid or it has expired.", and posting one that was spent between page load and submit flashes "The link is invalid or it has expired."; both redirect to `/users/log-in`. Login is required at confirmation as pre-stuffing defense and MUST NOT be weakened.
- **Sessions**: `log_in_user/3` renews the session (except when the same user re-authenticates), honors and deletes `user_return_to`, and sets `live_socket_id`; remember-me is a signed cookie `_mc_emcomm_web_user_remember_me` valid 14 days, `Secure` in production; a session token older than 7 days is reissued on the next request. Logout deletes the token, broadcasts `disconnect` to the user's LiveViews, and clears the cookie. Password changes expire every other token. With no `user_return_to`, login lands on `/` (or `/users/settings` when an already-logged-in user re-authenticates). Flashes: "Welcome back!" (login), "User confirmed successfully." (confirmation), "Logged out successfully." (→ `/`), "Password updated successfully!" (→ `/users/settings`).
- **Account** (`/users/settings`, labelled "Account" in menus): change email (`#email_form`; a confirmation link valid 7 days goes to the new address, flashing "A link to confirm your email change has been sent to the new address."; following it flashes "Email changed successfully." or "Email change link is invalid or it has expired."), change password (`#password_form`, 12–72 chars, rotates the session; an account that already has a password must supply it as `#user_current_password`, verified only on submit, while a magic-link-only account sets its first password without one), additional email addresses (`#additional-emails`, §29), and a two-factor status line with a link to enrollment. The settings and two-factor pages require **sudo mode**: the on_mount hook accepts an authentication at most 10 minutes old (`Accounts.sudo_mode?/2` defaults to 20 minutes for controller assertions); otherwise "You must re-authenticate to access this page."

### 9.3 Two-factor authentication (optional per user)

- **Enrollment** (`/users/settings/two-factor`, sudo): "Begin" generates a 20-byte secret held only in the LiveView, renders an `otpauth://` QR (`#two-factor-qr svg`, issuer "Monroe County ARES/RACES") and the base32 manual key (`#two-factor-secret`), and asks for a code (`#two_factor_confirm_form`). Nothing persists until a correct code confirms; then the secret, `totp_confirmed_at`, and `totp_last_used_at` are set and eight recovery codes are shown **once** (`#recovery-code-0..7`, dismissed with `#two-factor-recovery-codes-done`). When enabled the page shows the unused count (`#two-factor-recovery-count`), Regenerate (issues a fresh batch, invalidating the old), and Disable.
- **Challenge**: when TOTP is enabled, **both** password and magic-link logins are parked — the magic link is consumed by the primary factor, no session token or remember-me cookie is minted, and the browser is sent to `/users/two-factor`. The parked login (`:pending_two_factor` in the signed session) carries only `user_id`, `remember_me`, the success flash, a timestamp, and an attempt counter — never a secret. It expires after 600 seconds and locks after 5 invalid codes ("Too many invalid codes. Please log in again."). The challenge page (`#two_factor_form`) uses a numeric input for authenticator codes and toggles to a free-form input for recovery codes (`#two-factor-use-recovery` / `#two-factor-use-totp`); it only posts. A wrong code flashes "Invalid code." and returns to the challenge; a missing or expired parked login flashes "Your login has expired. Please log in again." and redirects to `/users/log-in`. Codes are verified and sessions minted **only** in `UserSessionController.verify_two_factor/2`; LiveViews never verify codes. Six trimmed digits route to TOTP (single use per window via `totp_last_used_at`), anything else to recovery codes (spent atomically with a single `update_all`); a recovery-code login appends "You used a recovery code; N remaining." Password updates re-login with `:skip_two_factor` because the user is already in sudo mode. Operator reset: `McEmcomm.Release.disable_totp/1` (DEPLOY.md § Runbook).

### 9.4 Member dashboard (`/app`)

Links to My Profile, Member Directory (`#dashboard-directory`, §30), Operations, Inventory, and Net Console. Every `/app` page MUST redirect a user who is neither an approved member nor an admin to `/` (§3); an admin passes with any profile or none.

### 9.5 Profile (`/app/profile`)

- `#profile-form`: name, call sign (upcased on save), license class, QTH address, and the `#emergency-contact` section (name, phone, relation; trimmed; all-or-nothing per §7.2). Saves flash "Profile updated."; a partial emergency contact is rejected with field errors. An admin with no member profile is sent back to `/app` with "Only approved members have a profile."
- `#qth-location`: a labelled section with a `map_picker` (`#qth-map`, `role="application"`) and its coordinate form (`#qth-map-coordinates`). A dropped pin (`point_selected`) or typed coordinates (`set_qth_point`) save the point **immediately**, independent of the profile form, and push `picker:set_point` so the pin follows; invalid coordinates flash the range message without saving. No quadrant is shown or stored.
- `#capabilities-section`: one full-row switch per active catalog capability (`input#capability-<id>` with `role="switch"`, `aria-labelledby` the name, `aria-describedby` the catalog description), saved instantly on toggle with a helper line saying so; claimed rows are tinted; each toggle announces "<name> added to/removed from your capabilities." through the flash live region.
- `#courses-section`: one row per active course with a "Completed on" date (real `<label for>`), an evidence file picker (one file, any type, `external:` presigned upload), the verified state, and a Save button whose accessible name includes the course name. Saving flashes "<name> saved."; failed saves show translated changeset errors; a rejected upload marks the picker `aria-invalid` with the reason beneath it.
- `#certifications-section`: one row per active certification with "Issued on", prerequisite status (the prerequisite course's name with a "met" / "not yet" badge, computed in the LiveView from the member's loaded courses — met when that course has a `completed_on`; `Certifications.prerequisite_met?/2` exists but the page does not call it), two upload slots (Position Task Book, certificate), verified state, and a named Save button. `verified` is admin-set. Position holdings and admin status are not member-editable.
- Per-record upload names are atoms interpolated from ids; the ids MUST be narrowed with `ParamHelpers.known_id/2` to records the page rendered so an event payload cannot mint atoms or crash the process.
- Course and certification rows MUST bind `phx-change` (`validate_course`, `validate_certification`): the LiveView client only tracks a chosen file through a change event, so without it Save records the date and silently drops the file. The typed date is kept in a per-row draft (`course_drafts`, `certification_drafts`) across the re-render each change triggers and cleared on a successful save.
- When a catalog is empty the section shows an empty state instead of a bare box (`#capabilities-empty`, `#courses-empty`, `#certifications-empty`): members are told nothing has been set up yet and that this is where they will record theirs once an administrator adds some; admins get a link to the admin page that fills it.

### 9.6 Admin dashboard and membership approval

`/admin` shows a pending-members badge ("N pending") when any member is pending and links to every admin page. `/admin/members` (`AdminLive.MemberIndex`) MUST show pending members in their own section (`#pending-members-section`, headed "Pending approval" with a count) above the main `#members` table: `#pending-members` lists name, call sign, and registration date with Approve (one click), Reject, and Audit, and is replaced by `#pending-members-empty` when nobody is waiting. `#members` lists every non-pending member: name, call sign, status, the emergency contact with a `tel:` link (`#emergency-contact-<id>`), positions (a popover multi-select of checkboxes, `#positions-form-<id>`, whose trigger is labelled "Positions held by <name>: …"; assigning a held position takes it over; checkboxes for unheld positions are disabled for non-approved members, and a forced assignment flashes "Only approved members can hold positions."), and actions: Deactivate (approved), Reactivate (inactive), Reopen (rejected), and Audit. Reject and Deactivate open `#reason-modal` / `#reason-form` (a reason is required and written to the audit row); an illegal transition flashes "That status change isn't allowed."; Audit opens `#audit-modal`, titled "Audit trail — <call sign>" (the name when there is no call sign), listing each transition newest first as from → to, its timestamp, and its reason. The page header carries an Invite member button (`#invite-member`) that opens `#invite-modal` / `#invite-form` (email, full name, optional call sign, live validation); submitting invites the member (§4), closes the modal, flashes "<name> is approved and has been emailed.", and lists them in `#members`; errors are shown against the field and keep the modal open. All modals close on their Cancel or Close button, backdrop click, and Escape.

### 9.7 Leadership positions (`/admin/positions`)

A table of positions in `sort_order` with, per row, Move up / Move down buttons (`#move-up-<id>`, `#move-down-<id>`; disabled at the ends; labelled "Move <name> up/down"), the holder or "Vacant", badges "admin" (`grants_admin`) and "notifies" (`notify_on_new_member`), Change holder, Edit, Delete. Rows can also be dragged (`reorder` hook on `#positions-rows`); a reorder whose id list no longer matches the catalog MUST be refused as stale ("The list changed underneath you"). Create/Edit open `#position-modal` (`#position-form`: name, sort order > 0, grants admin, notify on new member). Delete MUST be refused while held ("A member holds that position"). `#change-holder-<id>` opens `#holder-modal` with a call-sign search (`#holder-search-form`, run on submit; partial and case-insensitive, **approved members only**, at most 10 ordered by call sign, results in a polite live region) and, while the position is held, a Vacate button. A new position is prefilled with the next sort order. Holding an admin-granting position opens `/admin/*` and shows the Admin menu link; an ordinary position does not.

### 9.8 Catalog CRUD

`/admin/capabilities`, `/admin/courses`, `/admin/certifications`: inline forms (`#capability-form`, `#course-form`, `#certification-form`: name, code, description, active) with New / Edit / Cancel / Delete (confirmed) and validation; certifications include `prerequisite_course_id` and `requires_task_book`, and the list shows the prerequisite course name.

### 9.9 Default locations (`/admin/locations`)

Create, edit, delete named rally points with `#default-location-form` (name, sort order), a `map_picker` (`#default-location-map`) and coordinate form (`#default-location-map-coordinates`); the list (`#default-locations`) is ordered by sort order, then name; the pending point is echoed in text (`#default-location-pending-point`); out-of-range coordinates report "Enter a latitude from -90 to 90 …" and push no event; Save is disabled until a point exists (or an existing record is being edited), and editing without re-dropping a pin keeps the existing point.

### 9.10 Documents (`/admin/documents`)

Upload a document (`#document-form`: title, file via presigned POST, `members_only` defaulting to true), toggle Activate/Deactivate, delete (removes the row; object deletion is the operator's concern). Saving without a file flashes "Choose a file first."; `documents.position` orders the list but has no UI.

### 9.11 Inventory

- **Admin** (`/admin/inventory`): create, edit, delete assets (`#asset-form`; image upload limited to `.jpg .jpeg .png .webp`, one file); "QR code" renders the inline SVG of §9.1.
- **Member list** (`/app/inventory`): active assets only, names and `public_id`s; each name MUST be a real link so the row works from the keyboard.
- **Detail** (`/app/inventory/:public_id`, reachable for any asset, active or not, with the id in any letter case): members see "Recent activity" — submitted sightings (call sign, submission time, note, verified flag) from the member projection. The page links to the sighting page and shows the presigned image. Admins additionally see "Sighting log" (every row, with visit time, IP, and "Seen by" — the member's name when the visiting account has a profile linked to the sighting, otherwise the account's email) and "Sighting map" (`#asset-map`, `static_map`) with `#map-filter` (mode select `#map-filter-mode`): since a date (defaulting to the asset's last-seen date, or today when it has never been located, `#map-filter-since`) or the last 5/10/20 located sightings, applied in SQL. A member MUST never see the filter, the map, or the admin columns. Unknown ids redirect to the list with "Asset not found."

### 9.12 Operations

- **Admin** (`/admin/operations`, `/new`, `/:id/edit`, `/:id/copy`): the index lists operations newest first by `starts_at` with real edit links; creating redirects to the edit page ("Operation created."), and saving an edit flashes "Operation updated.". `#operation-form`: title, description, starts/ends, visibility. `#location-form`: name, geofence radius (prefilled 500), a `map_picker` (`#location-map`) with coordinates (`#location-map-coordinates`) echoed in `#location-pending-point`; Add (disabled until a point exists) / Remove (confirms); a blank name on an operation's first location becomes "Primary Site", and on any later location a name is required. `#attachment-form`: one file via presigned POST plus a **required** description (enforced by the changeset; saving without a file flashes "Choose a file first."); deleting an attachment confirms, and for a GPX file the confirmation says its routes go too. Delete removes the operation after a confirmation. The edit page also manages the operation's tactical call signs (`#tactical-form`, `#tactical-call-signs`; §33). **Copy** (`#copy-operation-<id>` on the index, `#copy-operation` on the edit page) opens the new-operation form at `/:id/copy` prefilled with the source's title, description, and visibility — never its window (`#copy-source-note`; the source's locations and attachments are listed in `#copy-locations` / `#copy-attachments`). Saving calls `Operations.copy_operation/3`, which in one transaction creates the operation, copies every location (name, point, radius, notes, position), and copies every attachment to a **fresh object key** via `Storage.copy_object/2` (recorded as uploaded by the copier), and copies every route (§31) as stored onto the copied attachment, then redirects to the copy's edit page. A `.gpx` attachment also draws routes and offers waypoints as locations (§31).
- **Member** (`/app/operations`): every visibility. Detail (`/app/operations/:id`): header with the time window, description, locations listed in text and drawn on a `static_map` with radius circles, GPX routes drawn on the same map and listed in `#operation-routes` (§31), attachments (description + filename, Download via a short-lived presigned URL; an id that matches nothing answers "no longer available" instead of crashing), an RSVP section (§7.28: counts in `#rsvp-counts` / `#rsvp-count-{yes,maybe,no}`; `#rsvp-form` with a response select and optional note, "Save RSVP" / "Update RSVP" (`#rsvp-submit`), flash "RSVP saved." (or "RSVPs closed when the operation ended." on a late submit), the member's current answer in `#rsvp-status`; the form is replaced by `#rsvp-closed` once the operation has ended; the list in `#rsvps` / `#rsvp-<id>` shows name, call sign, response, and note, with `#rsvps-empty` when there are none), attendance list with source, and "Mark my attendance" (`source = manual`, flash "Attendance recorded."). RSVPs and attendance are independent: attendance is recorded for whoever shows up. "Mark my attendance" and the RSVP form are offered only to a viewer with an approved profile; an admin without one sees the lists but cannot answer. The header carries a visibility badge. Each location has a "Nearest stations" button that ranks the stations on the operation's nets, or members by home location when no net is on the air (§32). The tactical call signs planned for the operation are listed in `#tactical-call-signs` and shown beside each RSVP (§33).
- **Public** (`/operations`): only `visibility = public` (past ones included), title and start time, empty state "No upcoming public operations", and a link to the member portal (`#member-operations-link`). `/operations/:id` renders a public operation; a members-only or nonexistent id produces the **same** redirect to `/operations` ("That operation isn't public.") so existence does not leak. An id that is not an integer is, as built, answered with a 400 error page instead (`Ecto.Query.CastError`, §22).

### 9.13 Net console and net page

See §14. The console (`/app/net`) lists active and past nets and hosts `#start-net-form` (name prefilled with the operator's local date from the `tz_offset_minutes` connect param, honored only as an integer within ±840 and otherwise UTC; required APRS keyword `#start-net-aprs-keyword`, optional operation `#start-net-operation` offering only operations **in progress**, disabled with the prompt "No operation in progress" when there are none, "No operation" otherwise); its lists are read at mount, not live; the net page (`/app/net/:id`) is the live roster, map, and controls, and while the net is on the air it ranks the stations nearest to a chosen place (§32).

## 10. PostGIS design

PostGIS is used ONLY for storing points, for geofence matching, for ranking the stations on a net by distance from a place (§32: `ST_Distance` on geography, meters, over one net's open check-ins, which the `net_session_id` index already narrows to a few dozen rows, so `net_checkins.location_point` has no GiST index; and, with no net on the air, `ST_Distance` over the approved members' `qth_point`), and for storing, measuring, and simplifying operation routes (§31: `ST_Length` on geography and `ST_Simplify`, once, on import; routes are never searched, so `path` has no GiST index). Matching MUST query `operation_locations` joined to operations whose `starts_at <= t <= ends_at` window contains the time of the form submission, using `ST_DWithin(location.point, sighting.point, location.geofence_radius_m)` on geography (meters), ordered by `ST_Distance`, limit 1, returning `{location, operation}` or nil. All searched point columns are GiST-indexed. No quadrant is computed geometrically; APRS filter radii are computed by the APRS-IS server, not PostGIS.

## 11. File storage

A private S3-compatible bucket holds all uploads (asset images, course evidence, certification task books and certificates, operation attachments, documents). `McEmcomm.Storage` dispatches to a `Storage.Client` behaviour with five callbacks — `presign_upload/2`, `presign_download_url/1`, `get_object/1`, `delete_object/1`, `copy_object/2` — implemented by `Storage.S3` over `ReqS3`. LiveView `allow_upload` MUST use `external:` with a presigned POST form from `ReqS3.presign_form/1` whose policy carries a `content-length-range` cap of 8,000,000 bytes (mirroring LiveView's default, because `external:` uploads bypass the server) and a one-hour expiry; the browser posts the file directly with the `S3` uploader. Viewing MUST use short-lived URLs from `ReqS3.presign_url/1` (300 s); `get_object/1` reads an object's bytes through a 60 s presigned GET and is used only to parse an uploaded GPX file (§31), since `external:` uploads never pass through the server; deletes presign a 60 s DELETE; copies are a signed server-side `PUT` on the destination key with `x-amz-copy-source` (used when copying an operation's attachments, §9.12), so the two operations never share an object. Keys are `<prefix>/<uuid>.<ext>` (extension lowercased; prefixes `member-uploads`, `documents`, `asset-images`, `operation-attachments`). Standard env vars `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_REGION`, `AWS_ENDPOINT_URL_S3` drive ReqS3 and `BUCKET_NAME` names the bucket; `AWS_ENDPOINT_URL_S3` is mirrored into `:storage_url` only so the CSP can name the bucket origin. Tests MUST stub the client (`McEmcomm.StorageMock`, Mox). Local development uses adobe/s3mock (which validates no signatures and ignores policy conditions — CONTRIBUTING.md § Setup).

## 12. Maps

Leaflet 1.9.4 is vendored (`assets/vendor/leaflet`, no npm) and bundled by esbuild with OpenStreetMap tiles from `MC_EMCOMM_MAP_TILE_URL`; marker images are served from `/images/leaflet/`. Two map components (`McEmcommWeb.MapComponents`, which also holds the `nearest_stations` list of §32); both open on Monroe County (43.1566, -77.6088, zoom 10) when they have nothing to show:
- `static_map` — read-only, `role="region"` with a required accessible name, driven by a `data-markers` JSON array of `{lat, lng, title, radius_m}` and an optional `data-routes` JSON array of `{name, color, lines}` (each line a list of `[lat, lng]` pairs; §31); draws a radius circle when `radius_m` is given and a polyline per route; fits the view to markers and routes together; redraws on data change; the page MUST list the same places and routes in text nearby. Popups are built as text nodes, never HTML strings, because titles and route names come from member-entered text and uploaded files.
- `map_picker` — one draggable marker, `role="application"` with a required accessible name and `aria-describedby` instructions, plus a latitude/longitude form that is the keyboard and screen-reader equivalent of clicking. Clicks and marker drags push `point_selected`; the form pushes `set_point` (or a per-page event); the server answers either with `picker:set_point` so the pin follows. Coordinates are validated server-side (`MapHelpers.parse_coordinates/1`, ranges ±90/±180).

The app MUST comply with the OSM Tile Usage Policy: identifying User-Agent, "© OpenStreetMap contributors" attribution, never bulk-download or offline-cache tiles. The tile origin MUST appear in the CSP `img-src`.

## 13. Geocoding

Nominatim is OPTIONAL and currently unused (map-click and typed coordinates are primary). If enabled, the app MUST comply with the OSMF Nominatim Usage Policy: absolute maximum of 1 request per second; an identifying User-Agent (`MC_EMCOMM_NOMINATIM_USER_AGENT` exists for this); results cached; no autocomplete or systematic queries; attribution displayed. Therefore geocode server-side, rate-limit, cache, and never geocode per keystroke.

## 14. Net logger

**Starting.** Any approved member starts a net from the console with a name (blank → the start date: the operator's local date on the console, the UTC date elsewhere), a required single-word APRS keyword unique among active nets (case-insensitive), and an optional operation. A net may only be assigned to an operation whose `starts_at`..`ends_at` window contains the present (`Operations.list_operations(active_at: now)`; `Net.start_session/2` and `Net.assign_operation/2` reject any other id with `operation_id: "must be in progress"`, so the MCP tools obey the same rule). The starter is stamped as `started_by_member_id`, becomes the initial net control operator, and — if they have a call sign — is logged as the first check-in with their QTH snapshotted. `{:nets_changed, :session_started}` is broadcast.

**Check-ins** (`#checkin-form`: call sign, optional tactical call sign `#checkin-tactical` (§33), location select `#checkin-location`, notes). The call sign is matched to a member (any status) case-insensitively. The location is a **snapshot copy** resolved server-side from a client ref: blank/`qth` → the member's `qth_point` labelled "QTH"; `default:<id>` → a catalog location; `op:<id>` → an operation location, honored only when the net is assigned to that operation; anything else → no location. Editing the catalog later MUST NOT change recorded check-ins. After saving, the server pushes `checkin_saved` and a colocated hook clears the form and returns focus to the call-sign field. Check-ins broadcast `{:checkin_added, c}` on `net_session:<id>` and reach every viewer's roster and map.

**Leave and return.** Each stint is its own row: "leaving" sets `ended_at` on the open check-in (`#checkout-checkin-<id>`), returning is a fresh check-in, and the roster shows every stint with its duration. Checking out the net control operator vacates the role. **Editing** (`#edit-checkin-<id>` opens `#edit-checkin-modal`) corrects call sign (re-matching the member), the tactical call sign (`#edit-checkin-tactical`; blank clears it, §33), notes, and the location snapshot (`#edit-checkin-location`: blank keeps, `default:<id>` or `op:<id>` replaces, `qth` re-snapshots, `none` — like any unrecognised ref — clears); edits propagate over PubSub. After the net ends the check-in form, Leave, net control, keyword, and operation controls are gone, but check-ins and the net's name stay editable; ending closes any open edit modal for every viewer, along with the keyword, operation, and net-control forms. `Net` itself refuses those changes, a new check-in, and a second end with `{:error, :ended}` (a retry of a recorded check-in still returns its row), and a stale page says "This net has ended."

**Net control** (`#net-control`): display-only; any approved member may Take (`#take-net-control`, hidden for the current operator), Vacate (`#vacate-net-control`, shown only while the role is held, confirms first; the role then shows "Vacant"), or Change (`#change-net-control` opens `#ncs-modal`, whose `#ncs-search-form` matches approved members whose call sign contains the text, 10 at most, ordered by call sign). The buttons are hidden once the net ends. Deleting the member vacates it; ending the net keeps the last operator on record.

**Other controls**: rename inline (`#edit-net-name` / `#net-name-form`, broadcast), edit the APRS keyword (`#edit-net-aprs-keyword` / `#net-aprs-keyword-form`, same validation, read-only once ended), assign or clear the operation (`#edit-net-operation` / `#net-operation-form`, whose `#net-operation-select` offers operations in progress plus the current assignment so an unchanged form still submits; adds its locations to the check-in select), and End net, which ends every open check-in at the session's `ended_at` and removes the check-in form for every viewer. Ending is open to any approved member by design.

**Map** (`#net-map`, `static_map`): while live it shows operators currently on the net with a known location; once ended it becomes the record of everyone who checked in with a location, with repeat stints at the same spot collapsed to one pin. APRS-placed check-ins show a "Position via APRS · <station>" badge (`#checkin-aprs-<id>`). While a place is chosen under "Nearest to" (§32) it is drawn as one more marker, titled "Nearest to: <name>".

**PubSub contract.** Per-session topic `net_session:<id>`: `{:session_ended, s}`, `{:session_renamed, s}`, `{:session_updated, s}`, `{:checkin_added, c}`, `{:checkin_updated, c}`. Global topic `nets`: `{:nets_changed, reason}` with reason ∈ `:session_started | :session_ended | :keyword | :operation | :checkin | :aprs_checkin` — the inputs of the APRS filter and of the header's active-net indicator (`ActiveNet` reacts only to start/end and halts the message; a LiveView needing the others attaches its own hook first with `ActiveNet.attach_before/3`, as the member operation page does, §32). A manual check-in and an APRS move of an already-tracked station are announced on the per-session topic only.

**APRS check-ins.** `McEmcomm.Aprs.Client` holds one receive-only APRS-IS TCP connection (`MC_EMCOMM_APRS_SERVER` default `rotate.aprs2.net`, `MC_EMCOMM_APRS_PORT` default `14580`, identifying call sign `MC_EMCOMM_APRS_CALLSIGN` default `WB2EOC`, `MC_EMCOMM_APRS_PASSCODE` default `-1` — the client never sends a packet whatever the passcode — radius `MC_EMCOMM_APRS_RADIUS_KM` default 25; connect timeout 10 s). It idles disconnected while its filter is empty: no net is active, or there is no default or operation location to listen around. Otherwise its server-side filter is one `r/<lat>/<lng>/<km>` term per distinct default-location and active-operation-location point (rounded to three decimals, sorted) plus one `b/<CALL-SSID>` budlist term per tracked station (`Aprs.Filter.build/3`; empty when there are no points; call signs that could break the line are dropped; a warning above 400 bytes). Filter changes are debounced 500 ms after `{:nets_changed, _}` and refreshed every 60 s; a connected socket receives an in-band `#filter` line; disconnects reconnect with exponential backoff (doubling 1 s → 60 s, reset on connect) and a 120 s idle timeout. `Aprs.Packet.position_report/1` accepts uncompressed, timestamped, compressed, and Mic-E positions (never status, message, object, item, telemetry, or weather packets) and yields `station`, base `call_sign` (upcased), `ssid`, `point`, `comment`; an SSID of `0` is no SSID, and out-of-range coordinates are rejected. `Net.record_aprs_position/1` handles each active net in its own `FOR UPDATE` transaction on the session row (safe against a repeated packet and a racing end): a comment containing the net's keyword (case-insensitive) checks the station in as a guest (`location_name "APRS"`, member linked by base call sign ignoring SSID) or **moves** the operator's existing open check-in to this station (its `location_name` becomes "APRS"); a station already tracked keeps moving the pin without the keyword until it leaves or the net ends; other SSIDs of the same operator are ignored unless they send the keyword, in which case they take over the same check-in row; an ended net records nothing. Processing is idempotent and never raises on a bad line.

## 15. Public pages

Content parity with the former site is required. Home (controller-rendered: hero with the emblem, "Who we are", "What we do", meeting cadence, registration call to action), About (mission; `#leadership-list` rendering **every** position from `Members.list_positions/0` in `sort_order` with approved holders' name and call sign or an italic "Vacant"; meetings on the fourth Thursday monthly except July, August, and December; a "Weekly Net & Repeaters" section (`#weekly-net`, `#repeaters`) publishing the Thursday 7:00 PM local net on the primary repeater, the 2 m primary W2ARM (146.610 MHz, -0.6 MHz offset (146.010 input), PL 110.9 Hz, Cobbs Hill, FM and P-25), the 70 cm W2ARM (444.450 MHz, +5 MHz offset, PL 110.9 Hz), and a note that the callsign changed from N2MPE; services; membership; contact address; `#social-links`; emergency-communications disclaimer), Training (FEMA IS-100/200/700/800 links, ARRL and AuxComm training, a profile link shown only to logged-in visitors), Resources (`#drive-folder-link`; active published documents with Download buttons; a visitor who is not an approved member or an admin — anonymous, or logged in but pending, rejected, or inactive — MUST see neither the titles nor the files of members-only documents, only `#members-only-note`; every download is re-checked server-side (a deactivated document is refused with "That file is no longer available."), and refused with "Log in as an approved member to download this file.", before redirecting to a presigned URL), Calendar (Google Calendar embed in an iframe with a title, Subscribe link, `#copy-ics-btn` with a `role="status"` announcement, ICS link), Donations (Zeffy link, check address, in-person). Leadership confirmed the repeater and net details on 2026-09-04 (Appendix B); changes to them MUST come from leadership. Meta descriptions, canonical links, and structured data are specified in §26.

## 16. Deployment

Stage runs on a DigitalOcean droplet; env prefix `MC_EMCOMM_`. Full operator procedures (provisioning, git delivery, deploy, systemd units, Cloudflare Tunnel and DNS) are in DEPLOY.md; the following are requirements.

**Database.** DigitalOcean Managed PostgreSQL 18 with PostGIS (the same major version as CI and local development). The app connects as the `mc_emcomm` user (the database owner) to the cluster's private VPC host on port 25060; the droplet is the cluster's only trusted source. `DATABASE_URL` carries the credential and lives only in the stage environment file (`/etc/mc-emcomm/app.env`), never in the repository. The managed cluster accepts only TLS and Ecto ignores `?sslmode=`, so TLS is configured in `config/runtime.exs`: with `DATABASE_CA_CERT_FILE` set, the server certificate MUST be verified against that CA and the host name in `DATABASE_URL`; `DATABASE_SSL=true` (verification against the OS trust store) is only a fallback. The admin user (`doadmin`) is never given to the app. Credential rotation resets the `mc_emcomm` password and replaces `DATABASE_URL` (DEPLOY.md § Runbook, "Rotating the database credential").

**Object storage.** A private S3-compatible bucket; credentials are supplied through the environment (`AWS_*`, `BUCKET_NAME`).

**Container and release.** A multi-stage Dockerfile (hexpm/elixir 1.20.5-erlang-29.2 on Debian trixie; runner debian-slim, user `nobody`) builds the release; `GIT_SHA` build arg is exposed at `/healthz/version` and as the OTel `service.version`. Release `mc_emcomm` with `opentelemetry_exporter: :permanent` before `opentelemetry: :temporary`; `rel/overlays/bin/migrate` runs `McEmcomm.Release.migrate/0` as the release command, `bin/server` starts with `PHX_SERVER=true`.

**Process supervision.** The app and the Cloudflare Tunnel (`cloudflared`) run as systemd units on the stage host; there is no local PostgreSQL unit. Readiness `GET /healthz/ready` and liveness `GET /healthz/live` are the health endpoints; the application MUST stay running continuously (the health probe, PromEx, the scrubber, and the APRS client are background processes). Metrics on `METRICS_PORT` (9091) are private and never published.

**Manual deployment only.** No CI workflow deploys. A stage deploy is a manual step (push to the stage bare repository, then the post-receive hook deploys, as documented in DEPLOY.md).

**Environment variables** (read in `config/runtime.exs`, or directly by `req_s3` and the OTLP exporter where noted):

| Variable | Required | Default | Purpose |
|---|---|---|---|
| `DATABASE_URL` | prod | — | Repo (`ecto://mc_emcomm:PASSWORD@PRIVATE_HOST:25060/mc_emcomm_stage`, no `?sslmode=`) |
| `DATABASE_CA_CERT_FILE` | prod (managed PostgreSQL) | unset | Cluster CA certificate; enables verified TLS to the database |
| `DATABASE_SSL` | no | unset | `true`/`1` enables TLS verified against the OS trust store when no CA file is set |
| `POOL_SIZE` | no | `10` | Repo connection pool size |
| `ECTO_IPV6` | no | unset | `true`/`1` connects to the database over IPv6 |
| `SECRET_KEY_BASE` | prod | — | Endpoint |
| `PHX_HOST` | prod | `example.com` | Public origin for canonical/OG URLs, sitemap, emails |
| `MC_EMCOMM_QR_BASE_URL` | no | `http://localhost:4000` | Origin encoded in QR codes; MUST match `PHX_HOST` |
| `RESEND_API_KEY`, `MAIL_FROM`, `RESEND_WEBHOOK_SECRET` | prod | — | Outbound mail (Resend via Swoosh) and inbound signature |
| `BUCKET_NAME`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_REGION`, `AWS_ENDPOINT_URL_S3` | prod | — | DigitalOcean Spaces (§11); only `BUCKET_NAME` is enforced at boot, the key, secret, and region are read by `req_s3` itself, and `AWS_ENDPOINT_URL_S3` is also mirrored into the CSP |
| `MC_EMCOMM_SIGHTING_RAW_RETENTION_DAYS` | no | `90` | Retention scrub (§20) |
| `MC_EMCOMM_MAP_TILE_URL` | no | OSM tile endpoint | Leaflet tiles and CSP `img-src` |
| `MC_EMCOMM_NOMINATIM_USER_AGENT` | no | dev placeholder | §13 |
| `MC_EMCOMM_APRS_SERVER`, `_PORT`, `_CALLSIGN`, `_PASSCODE`, `_RADIUS_KM` | no | `rotate.aprs2.net`, `14580`, `WB2EOC`, `-1`, `25` | §14 |
| `MC_EMCOMM_MCP_ENABLED` | no | `true` in dev/test, `false` in prod | Turns the MCP connector and its OAuth routes on (§28) |
| `MC_EMCOMM_MCP_RESOURCE_URL` | no | `https://PHX_HOST/mcp` (prod), `http://localhost:4000/mcp` | Canonical MCP endpoint, RFC 8707 resource, and token audience; MUST equal the URL users enter in Claude |
| `MC_EMCOMM_OAUTH_ISSUER` | no | `https://PHX_HOST` (prod), `http://localhost:4000` | Authorization server issuer; the OAuth endpoints and `.well-known` documents hang off it |
| `MC_EMCOMM_MCP_ACCESS_TOKEN_TTL`, `_REFRESH_TOKEN_TTL`, `_AUTH_CODE_TTL` | no | `900`, `2592000`, `60` | Token and code lifetimes in seconds |
| `MC_EMCOMM_MCP_RATE_LIMIT` | no | `120` | Requests per minute per client IP on every `:mcp_api` route and, additionally, per token on `POST /mcp` |
| `MC_EMCOMM_MCP_STATIC_CLIENT_ID`, `_SECRET` | no | unset | Optional pre-registered OAuth client for Claude's Advanced settings |
| `METRICS_PORT` | no | `9091` | Private Prometheus listener |
| `OTEL_EXPORTER_OTLP_ENDPOINT` (+ `_HEADERS`, `_PROTOCOL`) | no | unset | Presence enables the OTLP trace exporter, which reads the other two itself |
| `PORT`, `PHX_SERVER`, `POOL_SIZE`, `ECTO_IPV6`, `DNS_CLUSTER_QUERY`, `GIT_SHA` | no | template defaults | Runtime plumbing |

Production also uses JSON logs (`LoggerJSON.Formatters.Basic`) with `request_id`, `trace_id`, `span_id`; `force_ssl` excluding the health paths; `Secure` cookies.

## 17. CI

`.github/workflows/ci.yml` runs on push to `trunk`/`main` and on every pull request with `contents: read`. Job `test` uses a `postgis/postgis:18-3.7` service (geofence tests MUST run against real PostGIS) and runs, in order: `mix deps.get`, `mix audit` (hex.audit + deps.audit with the acknowledged advisory ids), `format --check-formatted`, `deps.unlock --check-unused`, `compile --warnings-as-errors`, `credo --strict`, `sobelow --config`, the `CLAUDE.md`/`GEMINI.md` bridge check, `usage_rules.sync --check`, and `mix test --cover` (90% threshold). Job `dialyzer` runs `mix dialyzer --format github` in `:dev` with PLTs cached under `priv/plts`. `mix prepush` mirrors the whole pipeline locally (raising the open-files limit first) and is wired to `.githooks/pre-push`; `mix precommit` is the five-step subset; `.githooks/pre-commit` runs only the format and credo steps. Local dev (`mix podman.up`) pins `postgis/postgis:18-3.7-alpine`, the same PostgreSQL and PostGIS versions as CI. PostgreSQL 18 is the newest major DigitalOcean managed PostgreSQL offers, so local, CI and stage stay on it until stage can move. A third workflow, `.github/workflows/openwiki-update.yml`, regenerates the `openwiki/` evidence index daily and on dispatch, exports it as a static site in `docs/`, pushes straight to `trunk`, and asks GitHub Pages to rebuild; it is the only workflow with write permissions (`contents`, `pages`, `id-token`) and the only place Node.js is used (§2's rule covers the application build).

## 18. Testing

The stack is ExUnit, the Ecto SQL Sandbox, `Phoenix.LiveViewTest`, LazyHTML, Mox (storage only), and Swoosh's test adapter. PhoenixTest (imported by `ConnCase`) and StreamData are dependencies that no test uses yet. Requirements:
- Geofence/PostGIS tests MUST run against real PostGIS, not a mock. `ReqS3.presign_form/1` and `presign_url/1` MUST be stubbed through `McEmcomm.StorageMock`.
- Sighting-flow tests MUST cover the disconnected HTTP-mount insert with its `user_id`, the anonymous redirect that records nothing, the connect update, geolocation grant/deny, session binding to the asset and the account, a typed call sign never linking another member, and the submit update including the `operation_attendance` row with its `sighting_id`, and MUST prove the member projection never selects the admin-only columns.
- Membership: table-driven tests for every legal and illegal transition with audit assertions, position vacating, and the deletion cascade. Positions: single-holder takeover, approved-only assignment, stale reorder, guarded delete, admin derivation through `Scope`.
- Permissions: one authorization test per `live_session` gate, plus LiveDashboard.
- Accounts: magic link, password, sudo mode, token reissue, TOTP enrollment/verification/replay, recovery-code single use, pending-two-factor expiry and lockout, user-enumeration parity.
- Net: location snapshots, net control, leave/return, editing, ending, keyword rules, APRS parsing, filter strings, the client against a fake APRS-IS server, and the packet decision table.
- MCP connector (§28): `server/discover` shape with `serverInfo`; every header, `_meta`, envelope, method, and Origin rule of the transport with its status and JSON-RPC code; deterministic `tools/list`; two requests sharing nothing; PKCE (wrong verifier, `plain`), inexact redirect URIs, single-use and 60-second codes, refresh rotation and reuse detection, audience mismatch, hashed storage, revocation, DCR, the static client; scope ∩ role at issuance and refresh; every tool's role and scope denial; the net flow and check-in idempotency; pagination; the member sighting projection.
- Later features (§29–§33): additional addresses, the session-bound claim link, the identical add-email answer, and every merge rule including the two-factor block; directory search, order, paging, and its column-limited queries; GPX parsing of hostile and malformed files, import idempotence, and waypoint import; nearest-station ranking against real PostGIS, de-duplication, and the home-location fallback; tactical call sign uniqueness on the air, carry-over, the operation plan, and their MCP tools.
- Accessibility assertions (§23) MUST be kept: skip link and main landmark, labelled nav, native disclosure menus, labelled theme toggle, new-tab notes, the on-air text alternative, input error wiring, modal labelling, hidden icons, switch semantics and labelled sections on the profile, named move buttons, `role="application"` maps with coordinate forms, real links in clickable rows, and the numeric-only challenge input toggling its pattern.
- Tests MUST assert against key element IDs and semantic selectors, never raw HTML. A test MAY be `async: true` only when it shares no mutable global state (the APRS client, the readiness flag, the mailer adapter swap, the storage-URL env, the `:mcp` config overrides for the disabled connector and the rate limit, and `mix sync` are synchronous). Fixtures reach `approved` through a real admin transition; APRS keywords are unique per test.
- Coverage is enforced by CI at 90% with dev tooling, the release migrator, test scaffolding, the real S3 client, and the generated `McEmcomm.PostgrexTypes` excluded.

## 19. Seeds

Idempotent dev seeds (`priv/repo/seeds.exs`, run by `mix ecto.setup` and `mix dev.server`) create: an admin account with an approved member profile, one fictional emergency contact, and the Director-at-Large 3 seat; the nine-seat positions catalog (President, Vice-President, Secretary with `notify_on_new_member`, Treasurer, Emergency Coordinator, Assistant Emergency Coordinator, Director-at-Large 1–3; none grants admin); nine further fictional members mirroring the real roster's *shape* — every other position filled except Assistant Emergency Coordinator (left vacant so About renders "Vacant"), one member holding Vice-President and Emergency Coordinator at once, two members without positions (one out of county), and one `pending` member with no QTH — the other eight approved through a real transition with fictional QTH points around Monroe County; every seeded account is confirmed and shares one dev password; the capabilities catalog (2m/70cm HT field-programmable, APRS, HF voice, with descriptions upserted on re-run); the courses catalog (AUXCOMM, IS-100, IS-200, IS-700, IS-800); the certifications catalog (AUXC with `prerequisite_course_id → AUXCOMM` and `requires_task_book`, COML, COMT); one members-only single-location operation (auto-named "Primary Site") and one public three-location operation; four default locations named NW/NE/SW/SE; and three sample assets with generated `public_id`s. Seeds create no sightings, nets, documents, or member training records. Real people MUST enter production only through the admin UI; the positions table is empty there until an admin creates it.

## 20. Privacy, retention & deletion

Member PII MUST never render on public routes; the only member data on a public page is the name and call sign of approved leadership holders. Approved members see one another's name, call sign, primary email address, license class, positions, and home location in the member directory (§30, on the web and through the MCP `search_members` tool) and nothing more: the street address, additional email addresses, and training records stay with the member and admins; membership status history is visible to admins only. Emergency contacts are visible to the member and to admins only. Sighting IP/UA/client-hint/geolocation data is visible ONLY to admins and MUST be excluded from member-facing queries at the query layer. Raw sighting telemetry is retained for `MC_EMCOMM_SIGHTING_RAW_RETENTION_DAYS` (default 90), after which `McEmcomm.RetentionScrubber` — a supervised GenServer on an hourly `Process.send_after` timer, NO Oban — MUST null `remote_ip`, `user_agent`, the three client hints, `accept_language`, `referer`, `point`, `accuracy`, `altitude`, `heading`, `speed` and set `scrubbed_at`, retaining `user_id`, `session_token`, the client environment, `geo_denied`, the timestamps (`visited_at`, `connected_at`, `located_at`), and the whole submission group. Rows are selected by a `visited_at` older than the cutoff and a null `scrubbed_at`, so a row is scrubbed once.

Replacing an uploaded training file, removing a record, or deleting a course or certification MUST delete the objects no record references any longer. Member deletion (`Members.delete_member/1`) MUST: purge the member's Spaces objects (course evidence, task books, certificates); rely on `delete_all` for audit rows about the member, positions, capability/course/certification records, RSVPs, planned tactical call signs (§7.31), and attendance; de-link sightings (`member_id` → null; `user_id` stays, so admins still see the account's email in the sighting log) and net check-ins (`member_id` → null, `call_sign` and `tactical_call_sign` text kept); vacate net control; leave the `users` row untouched so audit rows the person wrote about others keep their actor; and refuse with `{:error, :has_started_net_sessions}` when the member started any net, so net history is never orphaned. The objects are purged only after the delete succeeds, so a refused deletion keeps the member's files.

Privacy-adjacent controls elsewhere: registration and login never reveal whether an email exists (§9.2); the `users` row's `totp_secret` and password are redacted in logs; the parked two-factor login carries no secrets (§9.3); every HTML response is `cache-control: no-store` (§24); crawlers never create sightings (§9.1).

## 21. Build history

The staged plan of the original specification is complete: Foundation; Members & membership; Catalogs; Storage & maps; Assets & sightings; Operations & geofence; Net logger; Hardening (retention scrub, privacy/deletion, CI PostGIS parity, stage deployment). The thresholds it set were resolved as follows: the template provided no remote-IP plug, so `RecordSighting` derives the client address itself (`McEmcommWeb.ClientIP`); user-agent parsing (ua_inspector) was wired up and later removed (2026-11-29 below); MPG PG17+PostGIS is the documented path with PG16 as the fallback.

Changes after the initial implementation, in order, with the specification they altered:

| Date | Change | Effect on this specification |
|---|---|---|
| 2026-08-30 | Security review: sighting `verified` mass assignment closed, LiveDashboard behind admin, sighting session bound to its asset, Secure cookies, presign size cap; CSP with per-request nonce; members-only resource titles hidden from anonymous visitors; `mix deps.audit` and sobelow in CI; event ids through `ParamHelpers` | §3, §9.1, §11, §15, §17, §24 |
| 2026-08-30 | Public content ported from the Hugo site; the single `role` enum replaced by relational positions | §7.19–§7.20, §15 |
| 2026-08-30 | Migration history squashed into one baseline | §7.24 |
| 2026-08-30 | Template inbox demo removed; webhook endpoint kept as a no-op extension point | §6, §7.22 |
| 2026-08-30 | Header user dropdown; Register link; named net sessions defaulting to the operator's local date; inline net rename | §14, §25 |
| 2026-08-31 | `mix podman.up/down`, `mix dev.server`; health probe and scrubber not started in test | §6, CONTRIBUTING § Setup |
| 2026-08-31 | Responsive layout: hamburger nav below `lg`, scrolling tables, wrapping inline forms | §25 |
| 2026-08-31 | Sighting call-sign prefill; user-agent parsing wired up; sighting map filter | §9.1, §9.11 |
| 2026-08-31 | Check-in editing and leave/return with durations; the starter logged as the first check-in; check-in edit and member audit/reason forms moved into modals; form reset and refocus after saving a check-in | §14, §23 |
| 2026-08-31 | Positions made single-holder with a managed catalog, drag reordering, takeover, holder search; positions may grant admin; leaving approved status vacates positions; Admin link shown to position-derived admins | §3, §4, §7.19–§7.20, §9.7 |
| 2026-08-31 | `mix prepush` CI mirror and pre-push hook | §17 |
| 2026-09-01 | Every HTML response `no-store` | §24 |
| 2026-09-01 | Exercises renamed to operations | throughout |
| 2026-09-01 | Quadrants replaced by point locations: default-locations catalog, check-in location snapshots, nets assignable to operations, net control role, live on-net map | §7.2, §7.16–§7.17, §7.21, §9.9, §14 |
| 2026-09-01 | An ended net's map shows every located check-in | §14 |
| 2026-09-02 | APRS position reports check stations into nets | §7.16–§7.17, §14 |
| 2026-09-02 | `Release.promote_admin/1`; the EmComm emblem, favicons, and manifest | §16, §25, DEPLOY § Runbook |
| 2026-09-03 | Optional TOTP two-factor authentication with recovery codes and `Release.disable_totp/1` | §7.1, §9.3 |
| 2026-09-03 | Header emblem pulses while a net is on the air; Member Portal and Admin links moved into the user menu; Home link; brand link targets the active net; `/app` and `/admin` pipe through `require_authenticated_user` | §8, §25 |
| 2026-09-03 | Pending members sectioned atop the admin members page; new-member emails to flagged position holders | §9.6, §27 |
| 2026-09-03 | Search and link-preview metadata, robots.txt and sitemap; the sighting page kept out of indexes and crawler visits not recorded | §9.1, §26 |
| 2026-09-03 | Operator procedures moved to DEPLOY.md | §5 |
| 2026-09-03 | **Screen-reader and keyboard accessibility pass** across the layout, components, and every LiveView | §23 |
| 2026-09-03 | Optional emergency contact on the member profile | §7.2, §9.5 |
| 2026-09-03 | Profile capabilities, courses, and certifications tidied and made accessible | §9.5, §23 |
| 2026-09-04 | README trimmed to a pitch; contributor detail moved to CONTRIBUTING.md | §5 |
| 2026-09-04 | Spec rewritten as SPEC.md; leadership confirmed and the About page published the net schedule, repeaters, and fourth-Thursday meetings; `GEMINI.md` bridge guarded like `CLAUDE.md`; stale `ResendMock` coverage entry and PostgreSQL 18 wording removed | §5, §15, §17, §22 |
| 2026-09-05 | **MCP connector**: hand-rolled MCP 2026-07-28 Streamable HTTP endpoint at `/mcp` with 32 tools, an in-app OAuth 2.1 authorization server (PKCE, DCR, resource indicators, refresh rotation, revocation), a consent screen, per-token and per-IP rate limiting, telemetry, and idempotent net check-ins | §2, §3, §6, §7.17, §7.25–§7.27, §8, §16, §18, §24, §28 |
| 2026-09-06 | Nets may only be assigned to an operation in progress; operations can be copied (locations and attachments carried over, attachment objects copied to new keys) | §9.12, §9.13, §11, §14 |
| 2026-09-08 | New-member notice moved from first confirmation to registration, so leadership hears about signups that never confirm | §4, §9.2, §27 |
| 2026-09-08 | Members are emailed when their membership is approved or reactivated | §4, §27 |
| 2026-09-10 | Profile course and certification rows bind `phx-change` so chosen files upload; empty catalogs show an empty state (admins linked to the catalog pages) | §9.5 |
| 2026-09-27 | Users can hold several email addresses and log in with any of them; claiming an address that belongs to another account merges that account in after a review page, and deactivates it | §4, §7.1, §7.29, §9.2, §27, §29 |
| 2026-09-27 | Member directory: approved members on a map and in a list searched by name, call sign, or email, sorted, and paged; the MCP `list_members` tool became the member-tier `search_members` | §3, §7.2, §7.24, §8, §9.4, §20, §28, §30 |
| 2026-11-29 | Sighting page moved behind login and each sighting records the visiting account; user-agent parsing, crawler detection, and the ua_inspector dependency removed (taking hackney and its advisories out of the lock); call sign no longer links a member | §3, §7.11, §7.24, §8, §9.1, §9.11, §16, §17, §24, §26, §29 |
| 2026-11-29 | **GPX routes**: a `.gpx` operation attachment draws its tracks and routes on the member operation map and offers its waypoints as locations; `saxy` added; two MCP read tools (`list_op_routes`, `get_op_attachment_url`) | §7.30, §9.12, §10, §11, §12, §28, §31 |
| 2026-11-29 | **Nearest stations**: the net page, the member operation page, and a new MCP read tool (`nearest_stations`) rank the stations on the air by straight-line distance from an operation location, a catalog location, or (net page and MCP) any point; `ActiveNet.attach_before/3` | §3, §9.12, §9.13, §10, §14, §28, §32 |
| 2026-11-30 | Nearest stations on the operation page fall back to members' home locations (`Members.nearest_members/2`) when no net is on the air for the operation | §9.12, §10, §32 |
| 2026-11-30 | **Tactical call signs**: a station can go by a name such as SAG1 on a net, given at check-in, on the roster, or planned per member on the operation beforehand; it leads wherever the station is named, including nearest stations; two MCP write tools (`set_net_tactical_call_sign`, `set_op_tactical_call_sign`) | §7.17, §7.31, §9.12, §14, §28, §32, §33 |
| 2026-11-30 | Specification audited against the code section by section: stale statements corrected (retention scrub, `cast/3` rule, seeds, admin members layout, login form, `noindex` list, MCP telemetry and tool hints, connector PII note), omissions filled (routes, flashes, limits, event names, component ids), and the defects the audit found recorded as open questions | throughout, §22, Appendix C |
| 2026-12-20 | Deployment database requirements corrected to DigitalOcean Managed PostgreSQL: private host over verified TLS, no local PostgreSQL unit, rotation of the `mc_emcomm` credential (no `schema_admin` role); `DATABASE_CA_CERT_FILE`, `DATABASE_SSL`, `POOL_SIZE`, `ECTO_IPV6` added to the environment table; storage references name DigitalOcean Spaces instead of Tigris | §6, §7, §16, §20 |

Two themes run through the history and are now requirements rather than afterthoughts: **authorization is enforced in the query and the context, not only in the template** (every security fix moved a check down a layer), and **every pointer-driven interaction has a keyboard and screen-reader equivalent** (§23).

## 22. Open questions / future work

Operational follow-ups: the positions catalog must be created by an admin on first deploy (§19); `.dialyzer_ignore.exs` is picked up by filename convention and is not referenced from `mix.exs`; the net page still calls `String.to_integer/1` on client-supplied ids instead of `ParamHelpers` — in `find_checkin/2` (used by `edit_checkin` and `check_out`) and in `assign_operation` — and `edit_checkin` raises on an id not in the roster, as `assign_net_control` does through `Members.get_member!/1`; `operation_rsvps.note` is `varchar(255)` while its changeset allows 500 characters (§7.28); `/operations/:id` rescues only a missing row, so an id that is not an integer is answered with a 400 error page rather than the redirect (§9.12); the tactical-call-sign rule is checked when a name is given or changed, not when a named check-in's call sign is corrected (§33); the consent screen is not switched off with `MC_EMCOMM_MCP_ENABLED` (§28). Future work: ICS-form generation from net logs; operation after-action report export; admin UI for marking sightings verified and for `source = admin` attendance; optional self-hosted Nominatim; FCC ULS call-sign lookup; per-user rate limiting of two-factor attempts (the counter is per cookie today); OAuth/OIDC *login* via Assent if ever wanted (CONTRIBUTING.md § Add-ons); MCP connector follow-ups listed in §28 (pending tools, Client ID Metadata Documents, token housekeeping).

## 23. Accessibility

Accessibility is a first-class requirement, not a polish step. The rules below are what the code and test suite enforce; new UI MUST follow them and the corresponding tests MUST be kept green.

**Landmarks and page structure.**
- Every page MUST begin with a skip link (`#skip-to-content`, off-screen until focused) targeting `main#main-content`, which carries `tabindex="-1"` so the jump actually moves focus.
- Site navigation MUST be a `<nav aria-label="Main">`; the page body is a single `<main>`; the footer is a `<footer>`. Sections that group related controls (profile capabilities, courses, certifications, QTH) MUST be `<section aria-labelledby>` with a visible heading.
- Every page sets a `page_title` rendered through `live_title` with the site suffix.

**Menus and disclosures.**
- The user menu and the mobile menu MUST be native `<details>/<summary>` disclosures with named toggles (`#user-menu-button` shows the user's display name; `#mobile-menu-button` has `aria-label="Menu"`). Global scripts close an open menu on Escape (returning focus to its summary), on an outside click, and when focus leaves it. The disclosure triangle is removed with CSS, never by replacing the element.

**Dialogs.**
- All dialogs MUST use the `<.modal>` component: a `<dialog>` opened with `showModal()` by the `Modal` hook so focus is trapped, Escape closes, and focus returns to the opener when the dialog leaves the DOM. It carries `aria-labelledby` pointing at its `<h2>` title; the backdrop is a real `<button aria-label="Close">`; every close path pushes the LiveView's `on_close` event exactly once, even when the server re-renders the dialog after a validation error.

**Forms and errors.**
- Every input MUST have a visible `<label for>` (or an `aria-label` where a label would be redundant, e.g. per-row file pickers named "<course> completion"). Inputs with errors MUST carry `aria-invalid="true"` and `aria-describedby` listing every error paragraph's id in order (`<id>-error-<n>`); valid inputs carry neither attribute. Selects and textareas follow the same rule. Upload errors render beneath the file picker the same way.
- Buttons that repeat across rows (Save, Edit, Delete, Move, Change holder, Log leaving, Edit check-in) MUST carry a per-row accessible name, either visible text plus an `.sr-only` suffix or an `aria-label` that names the record.
- Action-only controls MUST be `<button>`s, never `<a phx-click>` without an `href`. Navigation MUST be real links (`<a href>`), including inside clickable table rows, so a row works from the keyboard.
- The two-factor challenge uses `inputmode="numeric"` with a digits-only `pattern` for authenticator codes and drops the pattern in recovery-code mode.
- The capability toggles are `<input type="checkbox" role="switch">` with `aria-labelledby` (short name) and `aria-describedby` (catalog description), and a helper line explains that changes save instantly.

**Pointer-only interactions MUST have a non-pointer equivalent.**
- Every map picker pairs the Leaflet canvas (`role="application"`, accessible name, `aria-describedby` instructions) with a latitude/longitude form that does the same job and is validated server-side; read-only maps are `role="region"` with a name, and the page lists the same places in text.
- Position reordering offers Move up / Move down buttons beside drag-and-drop; the end-of-list buttons are `disabled`, not silently inert.
- Copy-to-clipboard buttons announce success in a `role="status"` region.

**Live regions and focus.**
- Flash messages render inside `#flash-group[aria-live="polite"]`; each flash is `role="alert"` with a labelled close button. Instant saves (capability toggles, course and certification saves) MUST announce through the flash region.
- Search results in modals (holder search, net control search) MUST render in an `aria-live="polite"` region, with the search input focused on open (`phx-mounted={JS.focus()}`).
- After a net check-in saves, focus MUST return to the call-sign field even though LiveView restores focus to the submit button after the ack (the colocated hook redirects it).

**Text alternatives and decoration.**
- Heroicons are `aria-hidden="true"`; every icon-only control carries an `aria-label`. The emblem image is decorative (`alt=""`) inside the brand link, whose text names the organization.
- The on-air state is conveyed in text: the brand link contains an `.sr-only` "(<net> is on the air)" and a `title`, not only the green glow; the emblem pulse honors `prefers-reduced-motion` by falling back to a static glow.
- External links that open a new tab include `<.new_tab_note />` ("(opens in a new tab)") inside the link text. Iframes and QR SVGs carry titles/names. Arrow glyphs in audit rows are `aria-hidden` with an `.sr-only` "to".
- Low-contrast secondary text (e.g. "Vacant") MUST be at least 70% opacity of the base content color.

**Keyboard focus.** `:where(a, button, summary, [tabindex]):focus-visible` MUST show a 2 px primary-color outline with offset on every interactive element, placed below daisyUI's own focus styles.

**Theme.** The color-theme toggle is a `role="group"` labelled "Color theme" of three named buttons (system/light/dark) whose `aria-pressed` the `ThemeToggle` hook keeps in step with the document's actual theme; both light and dark themes MUST keep their daisyUI contrast pairs.

## 24. Security hardening

- **Content-Security-Policy** (`Plugs.ContentSecurityPolicy`, per request): `default-src 'self'; base-uri 'self'; object-src 'none'; frame-ancestors 'self'; form-action 'self'; script-src 'self' 'nonce-<16 random bytes>'; style-src 'self' 'unsafe-inline'; font-src 'self' data:; img-src 'self' data: <tile origin> <storage origin>; connect-src 'self' <storage origin>; frame-src 'self' https://calendar.google.com`. `script-src` MUST stay nonce-only; `style-src` keeps `'unsafe-inline'` because Leaflet and LiveDashboard write style attributes. The only executable inline script is the theme bootstrap in the root layout, which carries the nonce (the JSON-LD block of §26 is a data block, never executed, and carries none); LiveDashboard receives it via `csp_nonce_assign_key`. The tile origin and the storage origin are each omitted when unset. The dev-only mailbox pipeline has no CSP.
- **Caching**: every HTML response and every health response MUST be `cache-control: no-store` (nonces, CSRF tokens, and session cookies must never be served from a shared cache); fingerprinted static assets keep long-lived public caching; robots.txt and sitemap.xml are `public, max-age=3600`.
- **Transport and cookies**: `force_ssl` in production (`rewrite_on: [:x_forwarded_proto]`; `/healthz/live` and `/healthz/ready` and the hosts `localhost`/`127.0.0.1` are excluded for the platform's private checks, `/healthz/version` is not); session and remember-me cookies `Secure` in production, `SameSite=Lax`; LiveView long-polling is disabled at the endpoint (`longpoll: false`) as defense in depth for CVE-2026-32689, and the client configures no `longPollFallbackMs`, so WebSocket is the only transport on both sides (a client-side fallback against a disabled endpoint would strand the page on a 404ing transport).
- **Mass assignment**: submitters cannot set `verified` or any id on a sighting; `is_admin`, TOTP columns, net control, APRS station, and location snapshots have no cast path; catalog `verified` flags use separate changesets.
- **Event parameters**: ids from LiveView events go through `ParamHelpers.id/1` (nil rather than raise) and `known_id/2` (only records the socket rendered); unknown attachment/document ids are answered, not dereferenced.
- **Authorization depth**: `live_session` on_mount hooks plus HTTP plugs (§3); document downloads and net/position actions re-check on the server; LiveDashboard requires admin in every environment; public operation lookups do not leak existence.
- **Authentication**: Argon2id with `no_user_verify` on misses; identical responses for known and unknown emails; magic links single-use, 15 minutes, bound to the address they were sent to; two-factor parking with expiry and lockout; sudo mode for account changes; an account merge needs the emailed link *and* the session of the account that asked for it, and never absorbs an account protected by two-factor authentication (§29).
- **Inbound webhook**: Svix-style verification implemented manually (HMAC-SHA256 over `id.timestamp.body`, `whsec_` key, ±300 s, constant-time compare, only `v1` signatures considered), raw body captured only for `/webhooks/*` and forwarded as `{:more, …}` so oversized bodies 413 instead of truncating; deliveries deduplicated on `svix-id`; processing asynchronous under `McEmcomm.TaskSupervisor`.
- **MCP connector** (§28): `/mcp` is an OAuth 2.1 resource server — bearer tokens are hashed before lookup, checked for expiry and revocation, and accepted only when their audience equals `MC_EMCOMM_MCP_RESOURCE_URL` exactly; no token is ever forwarded anywhere. The authorization server accepts PKCE S256 only, requires the RFC 8707 `resource`, binds every code to its client, redirect URI, challenge, resource, and scopes, redeems codes once under `FOR UPDATE`, rotates refresh tokens and revokes a family on reuse, and never redirects to an unregistered URI. Every request and tool call re-derives the caller's live role; a token never carries a scope the role does not permit. The `Origin` header, when present, must be the app, Claude, or loopback; CORS never echoes a wildcard. Raw tokens, codes, and secrets appear in no log line and no error message; the consent screen is the only browser-session route and is CSRF-protected by LiveView.
- **Supply chain**: `mix audit` (hex.audit + mix_audit) and `sobelow --config` (`exit: "low"`) run in CI and `mix prepush`; sobelow findings (`Config.CSP`, `DOS.BinToAtom`, `Config.CSRFRoute`, `XSS.Raw`) are recorded with rationale in `mix.exs` and `.sobelow-conf` and MUST be revisited when the app grows a new `raw/1`, an unprotected route, or another interpolated atom. The `Config.CSRFRoute` acknowledgement now also covers the MCP and OAuth `POST` routes, which are authenticated by bearer token or client credentials rather than by session.
- **Secrets**: never committed; all production secrets come from the environment in `config/runtime.exs`; database connection strings MUST be treated as tainted and rotated per DEPLOY.md.

## 25. Layout, navigation & theming

`Layouts.app/1` (attrs `flash`, `current_scope`, `active_net`) renders: the skip link; a `navbar` header whose brand (`#header-brand`: emblem + "Monroe County ARES/RACES") links to the most recently started net on the air (`/app/net/:id`) or `/` otherwise, with the emblem (`#header-emblem`, `data-active-net`) pulsing green via the `net-active` class while a net is live; a desktop nav (Home, About, Training, Resources, Operations, Calendar, theme toggle, then either the user menu or Register/Log in) shown from `lg` up; and a hamburger `#mobile-menu` below `lg` mirroring the same items. The user menu (`#user-menu`, labelled with call sign, else member name, else the email local part) holds Member Portal (`#user-menu-portal`), Admin (`#nav-admin`, when `Scope.admin?`), My Profile (approved members), Account, and Log out. `<main>` constrains content to `max-w-4xl`; the footer (`#site-footer`) lists Email Us, Facebook, X, Groups.io, and Calendar, the copyright year, and the tagline. Tables are wrapped in `overflow-x-auto`; inline forms wrap on narrow screens; inline form buttons align with their inputs.

`@active_net` is provided in every live_session by `McEmcommWeb.ActiveNet` (subscribes to the nets topic, recomputes on start/end) and by the home controller directly, so the indicator lights and darkens live on already-mounted LiveViews; the controller-rendered home page shows the state as of its load. A logged-out visitor who follows the brand link to a net is returned to it after logging in.

Theming: daisyUI 5 with a light theme (default) and a dark theme (`prefersdark`), Tailwind 4, Heroicons. The theme choice lives in `localStorage["phx:theme"]` and on `<html data-theme data-theme-source>`, applied before paint by the nonce-bearing inline script; "system" follows `prefers-color-scheme` live. The favicon set (ICO, SVG, Apple touch icon, manifest icons) is generated from the emblem, with `theme-color` `#222983`; `site.webmanifest` names the app "Monroe County ARES/RACES" (short name "MC EmComm", standalone display).

## 26. SEO & crawlers

Every page MUST emit a meta description (its own, falling back to the organization blurb), Open Graph (`og:type`, `og:site_name`, `og:title` "<title> · Monroe County ARES/RACES", `og:description`, `og:url`, a 512 px PNG `og:image`) and Twitter card tags (`summary`, `@MCARESNY`), and schema.org `Organization` JSON-LD (name, legal name, URL, logo, contact email, postal address, `sameAs` social profiles; `<` escaped). Indexable pages emit `<link rel="canonical">` built from the configured public origin and the request path with no query string; pages that set `noindex` (login, confirmation, two-factor challenge, the sighting page, the account-merge review, the OAuth consent screen) emit `<meta name="robots" content="noindex, nofollow">` and no canonical. Registration is indexable. Public operations describe themselves from their own description (truncated to 160 characters).

`/robots.txt` (generated) MUST disallow `/a/`, `/app` and `/app/`, `/admin` and `/admin/`, `/dev/`, `/users/`, allow `/users/register`, and name the sitemap. `/sitemap.xml` (generated) MUST list the public paths (`/`, `/about`, `/training`, `/resources`, `/operations`, `/calendar`, `/donations`, `/users/register`) and every **public** operation with a `lastmod`. The sighting page is additionally protected by the `x-robots-tag: noindex, nofollow` response header, and because the page requires login a crawler never creates a sighting (§9.1). Absolute URLs everywhere (canonical, OG, sitemap, emails, QR codes) MUST derive from `PHX_HOST` / `MC_EMCOMM_QR_BASE_URL`, never from the request host.

## 27. Notifications & email

Outbound mail goes through Swoosh's Resend adapter from `{"Monroe County ARES/RACES", MAIL_FROM}` (local mailbox adapter in dev, test adapter in test). Account mail: "Confirmation instructions" (an unconfirmed user) or "Log in instructions" (the magic link, to the address typed), "Update email instructions" (to the new address), and — sent to the address being added (§29) — either "Confirm your additional email address" or, when the address already belongs to an account, "Another account is trying to claim this email address", which MUST name the claiming account, say that following the link merges the two accounts and deactivates the one holding the address, and say that ignoring it changes nothing. A delivery failure MUST NOT crash the LiveView that requested it: registration still creates the account and tells the member to request a login link later, the email-change form reports that the message could not be sent, and the magic-link form keeps its neutral flash (an error there would reveal whether the address is registered); every failure is logged with the user id, never the address. Membership mail failures are logged the same way, and one failed new-member notice MUST NOT stop the others. Membership mail: when a new account registers, `Members.notify_new_member_registered/1` MUST email the users of approved holders of every `notify_on_new_member` position — deduplicated, one message per recipient so addresses are not shared — with subject "New member awaiting approval: <name>", the member's name, call sign (or "none given"), account email, a note that the address is not yet confirmed, a link to `/admin/members`, and a line explaining why the recipient received it. The notice fires at registration rather than first confirmation so leadership hears about a signup even when the confirmation email never reaches the member. Delivery runs under `McEmcomm.TaskSupervisor` so a mail outage can never fail the registration; confirmation and later logins send nothing. When a member transitions into `approved` (§4), `MemberNotifier.deliver_membership_approved/2` MUST email the member with subject "Your Monroe County ARES/RACES membership is approved", greeting them by name and linking to `/users/log-in`; it too runs under the task supervisor after the transaction commits, so a mail outage can never fail an approval. When an administrator invites a member (§4), `MemberNotifier.deliver_invitation/2` MUST email the invitee with subject "You're invited to Monroe County ARES/RACES", greeting them by name, stating that the membership is already approved, and linking to `/users/log-in` with instructions to request a login link for their address; the message MUST NOT carry a login token (login links expire within minutes); it runs under the task supervisor after the transaction commits. Inbound: `POST /webhooks/resend` (§24) records the delivery and hands the event to `Inbound.handle_event/1`, a no-op extension point.

## 28. MCP connector

The connector lets Claude clients (Claude.ai, Claude Desktop, Claude mobile, Claude Code) and the MCP Inspector drive the member portal through the Model Context Protocol, acting as a real signed-in member and limited to what that member may do on the website. It is hand-rolled on Plug and Phoenix — no MCP or OAuth framework dependency — and reuses the `phx.gen.auth` users, `Accounts.Scope`, and every context function and permission check the LiveViews use. It lives in the same codebase, deploy, and database, is switched on by `MC_EMCOMM_MCP_ENABLED`, and answers 404 on every `:mcp_api` route when off. As built, the consent screen (`/oauth/authorize`, `:browser`) is not gated by the flag: with the connector off it still renders, though no client can register or redeem a code (§22).

**Protocol posture.** The server speaks MCP revision **2026-07-28 only** — the stateless revision. There is no `initialize` handshake, no `Mcp-Session-Id`, no `ping`, no SSE, and no legacy fallback. A request that omits `MCP-Protocol-Version` or names any other version receives HTTP 400 with JSON-RPC error `-32022` (`UnsupportedProtocolVersion`) whose `data` lists `supported` (and, redundantly, `supportedVersions`) as `["2026-07-28"]` and echoes `requested`. A missing header is deliberately answered as an unsupported version rather than a header mismatch so a pre-2026 client gets the one diagnostic it can act on. Consequently only clients that implement 2026-07-28 can use the connector; Claude's clients do, and this is an accepted constraint. Nothing about a request is remembered between requests: every request is fully described by its bearer token, its headers, and its body, which is what makes overlapping old and new releases and multiple nodes safe by construction (the rate limiter's counters are node-local by design and are an abuse brake, not a quota).

**Endpoint map.** All on the main Bandit listener, none on the private metrics port (§8 has the pipelines):

| Method + path | Purpose | Auth |
|---|---|---|
| `POST /mcp` | MCP JSON-RPC endpoint | Bearer required |
| `GET /mcp`, `DELETE /mcp` | Always 405 (`Allow: POST, OPTIONS`) | — |
| `OPTIONS /mcp` and the OAuth endpoints | CORS preflight, 204 | — |
| `GET /.well-known/oauth-protected-resource` (also `/mcp`-suffixed) | RFC 9728 protected resource metadata | Public |
| `GET /.well-known/oauth-authorization-server` | RFC 8414 authorization server metadata | Public |
| `POST /oauth/register` | RFC 7591 dynamic client registration | Public |
| `GET /oauth/authorize` | Consent screen (authorization code + PKCE) | Browser session |
| `POST /oauth/token` | Token endpoint | Client auth |
| `POST /oauth/revoke` | RFC 7009 revocation | Client auth |

**Transport rules (`McEmcommWeb.MCP.Transport`, `McEmcomm.MCP.Protocol`).** `POST /mcp` carries exactly one JSON-RPC 2.0 message; batches and JSON-RPC responses are `-32600`. A malformed body is `-32700` with a null id (the endpoint's `MCPBodyParser` decodes `/mcp` bodies itself so this is a JSON-RPC error, not the generic 400); a non-JSON content type is `-32600`. Notifications receive 202 with no body and are exempt from the header requirements. Every response is one JSON document with `Content-Type: application/json` and `cache-control: no-store`. `Mcp-Method` MUST be present on every request and equal `method`; `Mcp-Name` MUST be present on `tools/call` and equal `params.name` (the `=?base64?…?=` sentinel encoding is decoded first); a missing or disagreeing header is 400 `-32020` (`HeaderMismatch`). Both headers are mirrored on the response. `params._meta["io.modelcontextprotocol/protocolVersion"]` MUST be present (absent is 400 `-32602`) and equal the header (otherwise `-32020`); `clientInfo` is used for display and telemetry only, never as a security input; `clientCapabilities` is accepted but not required. `traceparent`, `tracestate`, and `baggage` in `_meta` are extracted into the OpenTelemetry context that parents the request span. Every result carries `resultType: "complete"` and `_meta["io.modelcontextprotocol/serverInfo"]` (`name` `mc_emcomm`, `title`, `version` = `GIT_SHA`). An `Origin` header, when present, MUST be the app's own origin, the issuer's or resource URL's origin, `https://claude.ai`, `https://claude.com`, or a loopback origin (`http` or `https`, any port); otherwise 403 (`-32600`, null id). The check applies to `POST /mcp`; on the OAuth endpoints a foreign Origin simply receives no CORS headers. An `Mcp-Session-Id` is ignored and never echoed.

Exactly three methods exist. `server/discover` returns `supportedVersions`, `capabilities: {"tools": {}}`, `instructions`, `ttlMs: 3600000`, `cacheScope: "public"`. `tools/list` returns the registry in a fixed order with `ttlMs: 300000`, `cacheScope: "public"`, and cursor pagination (an unknown cursor is `-32602` here; on a list tool it is an `isError` result); the list does not vary by caller. `tools/call` runs the pipeline in `McEmcomm.MCP.Tools.Registry`: unknown tool → `-32602`; the token lacks a scope the caller's role *could* hold → HTTP 403 with `WWW-Authenticate: Bearer error="insufficient_scope", scope="…", resource_metadata="…"` (the step-up case); the role can never hold it → an ordinary result with `isError: true`; then the live role check, `inputSchema` validation, the tool itself, and `outputSchema` validation of `structuredContent`. Any other method is 404 with `-32601`. Protocol failures are JSON-RPC errors; everything a model could act on — an account without an approved profile, invalid arguments, a business-rule refusal, a record that does not exist — is a `CallToolResult` with `isError: true` and one actionable sentence. A crashing tool is caught and reported without internal detail (the detail goes to the log); no response ever says merely "Internal Server Error". Permission failures happen before any lookup, so they never reveal whether a record exists.

**OAuth 2.1 authorization server (`McEmcomm.OAuth.*`, `McEmcommWeb.OAuthController`, `McEmcommWeb.OAuthLive.Consent`).** `/mcp` is an OAuth 2.1 resource server and the app hosts its own minimal authorization server for it. Discovery: the RFC 9728 document (`resource` = `MC_EMCOMM_MCP_RESOURCE_URL`, `resource_name`, `authorization_servers` = `[MC_EMCOMM_OAUTH_ISSUER]`, `scopes_supported`, `bearer_methods_supported: ["header"]`) at the root well-known path and at the `/mcp`-suffixed one, and the RFC 8414 document (`issuer`, the four endpoints, `scopes_supported`, `response_types_supported: ["code"]`, `response_modes_supported: ["query"]`, `revocation_endpoint_auth_methods_supported` (the same three as the token endpoint), `grant_types_supported: ["authorization_code", "refresh_token"]`, `code_challenge_methods_supported: ["S256"]`, `token_endpoint_auth_methods_supported: ["none", "client_secret_post", "client_secret_basic"]`, `authorization_response_iss_parameter_supported: true`). Client registration: RFC 7591 (`redirect_uris`, `client_name`, `token_endpoint_auth_method`, `grant_types`, `response_types`, `application_type`; no `User-Agent` filtering) plus one optional static client from `MC_EMCOMM_MCP_STATIC_CLIENT_ID`/`_SECRET` for Claude's Advanced settings. A redirect URI may be registered only if it is `https://claude.ai/api/mcp/auth_callback`, `https://claude.com/api/mcp/auth_callback`, or an `http` loopback URI (`127.0.0.1`, `localhost`, `::1`, any port, no fragment — Claude Code and the MCP Inspector). At authorization time the presented URI MUST equal a registered one exactly, except that a registered loopback URI matches on any port with the same host, path, and query (RFC 8252 §7.3), and the static client, which has no registration, may use any URI the allowlist accepts. Registration answers 201 (`client_id`, `client_id_issued_at`, and for a confidential client `client_secret` with `client_secret_expires_at: 0`) or 400 `invalid_redirect_uri` / `invalid_client_metadata`; it takes 1–10 redirect URIs, ignores a submitted `client_id` or `client_secret`, and defaults an omitted `token_endpoint_auth_method` to `client_secret_basic` and omitted `grant_types` / `response_types` to the full sets. Authorization endpoint: `response_type=code` only (`unsupported_response_type`), PKCE `S256` only (`plain`, a missing challenge, and a malformed one are `invalid_request`), a mandatory `resource` equal to `MC_EMCOMM_MCP_RESOURCE_URL` (`invalid_target` otherwise), known scopes only (`invalid_scope`; an absent `scope` requests every scope the role permits). A bad `client_id` or unregistered `redirect_uri` renders an error page and never redirects; every other error and a Deny (`access_denied`) redirect to the verified URI with `error`, `error_description`, `state`, and `iss` (RFC 9207). The consent screen reuses the browser session — an anonymous visitor goes through the normal login and is returned with the full query string — shows the client name, the redirect host (with a warning for loopback), the scopes that will be granted, and the requested scopes the account cannot hold; only an approved member or admin can Approve, and Approve is absent when no scope can be granted. Approval mints a single-use code, valid `MC_EMCOMM_MCP_AUTH_CODE_TTL` seconds (60), bound to `{user, client, redirect_uri, code_challenge, resource, scopes}`. Token endpoint (form-encoded): `authorization_code` verifies the client (`none` + PKCE, or a secret by `client_secret_post`/HTTP Basic), the exact redirect URI, single use, expiry, PKCE, and `resource` when given, then issues an opaque access token (`MC_EMCOMM_MCP_ACCESS_TOKEN_TTL`, 900 s, `aud` = resource) and an opaque refresh token (`MC_EMCOMM_MCP_REFRESH_TOKEN_TTL`, 30 days); `refresh_token` rotates (the presented token is revoked, a new pair is issued in the same family, scopes re-intersected with the live role) and a rotated token presented again revokes its whole family; every grant failure is 400 `invalid_grant`, including a refresh by an account whose live role now permits no scope, which also revokes the family. Any other `grant_type` is 400 `unsupported_grant_type` and a missing one 400 `invalid_request`. An unknown client or bad client credentials, on the token and revocation endpoints alike, is 401 `invalid_client` so a Claude connection whose DCR record vanished re-registers. Revocation accepts either token kind; a refresh token takes its family. Codes, tokens, and client secrets are stored as SHA-256 digests only (§7.25–§7.27); raw values are never stored or logged.

**Enforcement on `/mcp` (`McEmcommWeb.Plugs.MCPAuth`).** The bearer token is hashed and looked up; it MUST be an access token, unrevoked, unexpired, and its audience MUST equal `MC_EMCOMM_MCP_RESOURCE_URL` byte for byte. Missing or invalid: 401 with `WWW-Authenticate: Bearer resource_metadata="<issuer>/.well-known/oauth-protected-resource"` (plus `error="invalid_token"` when a token was presented). No `scope` hint is sent on the 401, so a client requests every scope in `scopes_supported` and the consent screen grants what the role permits in one round. The server never forwards a client's token anywhere.

**Scopes and roles (`McEmcomm.OAuth.Scopes`).** Three scopes name areas of the API; the tier (§3) decides who may hold them:

| Scope | Covers | Approved member | Admin |
|---|---|---|---|
| `emcomm:member` | Net logger and nearest stations, own profile, the member directory, and equipment, catalog, location, and document reads | Yes | Yes |
| `emcomm:operations` | Operations reads and own attendance; operation writes additionally require admin | Yes | Yes |
| `emcomm:membership` | Administration: membership and catalog/equipment/location writes | No | Yes |

A pending, rejected, or inactive member and a user without a profile can hold no scope. The effective set is the intersection of the requested scopes and the role's permitted set, computed at consent and again on every refresh; a token never carries a scope the role does not permit, and every `tools/call` re-checks the live role with `Scope.approved_member?/1` / `Scope.admin?/1` on top of the scope. Tools that write as a member (net writes, RSVP, attendance, profile update) additionally require the caller's own approved profile, as the web UI does; an admin account without one is told so. `get_my_profile`, like every tool, requires an approved member or an admin, and returns a profile only when the caller has one; the net reads need no profile.

**Rate limiting (`McEmcomm.MCP.RateLimiter`, `McEmcommWeb.Plugs.MCPRateLimit`).** A fixed-window `:ets` counter, `MC_EMCOMM_MCP_RATE_LIMIT` requests per minute, keyed by client IP (`CF-Connecting-IP` from a loopback peer, else the peer) on every `:mcp_api` route (not the consent screen) and additionally by token id on `POST /mcp` after authentication; over the limit is 429 with `Retry-After`.

**Telemetry.** `[:mc_emcomm, :mcp, :request, :stop]` per dispatched message (measurements `duration`, `count`; metadata `method`, `tool`, `user_id`, `outcome` ∈ `ok | accepted | error | tool_error | method_not_found | insufficient_scope`) — a request rejected before dispatch (401, 429, Origin, parse, or header checks) emits none; `[:mc_emcomm, :mcp, :tool, :start|:stop]` per executed tool (a crash is caught inside the span and reported as `:stop` with `outcome: :error`, so `:exception` is effectively never emitted, and an unknown tool or a step-up 403 emits no tool event); and `[:mc_emcomm, :mcp, :oauth]` per OAuth operation (`operation`, `outcome`), exposed to Prometheus by `McEmcomm.PromEx.MCPPlugin` and to LiveDashboard by `McEmcommWeb.Telemetry`. Each of the three methods runs in an OpenTelemetry span `mcp.<method>` with `mcp.method.name`, `mcp.protocol.version`, `mcp.tool.name`, `mcp.client.*`, and `enduser.id`. No event, span, or log line carries a token, code, or verifier.

**Tool catalog (`McEmcomm.MCP.Tools.Registry`, 40 tools).** Names are `snake_case`, ≤ 30 characters; every tool has a `title`, `description`, `inputSchema`, `outputSchema`, and accurate `readOnlyHint`/`destructiveHint`/`idempotentHint`, plus `openWorldHint: false` and `annotations.title`; reads and writes are separate tools; list tools paginate with an opaque cursor (50 per page); ids returned by list tools are the ids other tools take; enums constrain statuses, visibilities, license classes, catalog kinds, RSVP responses, and attendance sources. JSON Schema validation is the hand-rolled subset in `McEmcomm.MCP.Schema` (`type`, `anyOf`, `enum`, `const`, `required`, `properties`, `additionalProperties: false`, `items`, `minimum`, `maximum`, `minLength`, `maxLength`, `minItems`, `maxItems`); nullable fields are expressed as `anyOf` single-type branches rather than `type: [..., "null"]`, which some MCP clients mis-read (the Inspector's `--strict` portability check passes clean); if full Draft 2020-12 validation is ever needed the single approved dependency is `jsv` (MIT), never `ex_json_schema`.

| Tool | Scope · role | Backing context call |
|---|---|---|
| `list_active_nets` (read) | member | `Net.list_active_sessions/0` |
| `start_net` | member · approved profile | `Net.start_session/2` |
| `add_checkin` (idempotent with `idempotency_key`) | member · approved profile | `Net.check_in/2`; `location` is `qth`, `none`, a catalog location name, or an operation location name, resolved to the existing `location_ref`; optional `tactical_call_sign` (§33) |
| `set_net_tactical_call_sign` (idempotent) | member · approved profile | `Net.set_tactical_call_sign/3` (§33): `net_id`, the station's `call_sign`, and `tactical_call_sign` (null clears); refused for an ended net and for a call sign with no open check-in |
| `end_net` (destructive, idempotent) | member · approved profile | `Net.end_session/1` |
| `list_net_checkins` (read) | member | `Net.get_session/1` |
| `nearest_stations` (read) | member | `Net.nearest_target/2`, `Net.nearest_stations/3` (§32): `net_id` plus exactly one of `location_id`, `default_location_id`, or `point`; optional `limit` 1–50, default 10 |
| `list_ops`, `get_op`, `list_op_rsvps`, `list_op_attendance` (read) | operations | `Operations.list_operations/1`, `get_operation/1`, `list_rsvps/1`, `list_attendance/1` |
| `list_op_routes` (read) | operations | `Operations.get_operation/1` (its `routes`, each with the attachment it was read from; the line itself is not returned) |
| `get_op_attachment_url` (read) | operations | `Storage.presign_download_url/1` for an attachment of the named operation: the same 300 s link the website's Download button uses, returned with `expires_in_seconds` |
| `rsvp_op` (idempotent) | operations · approved profile | `Operations.rsvp/3` (yes, maybe, no, optional note; refused once the operation has ended) |
| `mark_op_attendance` (idempotent) | operations · approved profile | `Operations.record_attendance/3` (`:manual`) |
| `set_op_tactical_call_sign` (idempotent) | operations · admin | `Operations.set_tactical_call_sign/3` (§33): `operation_id`, `member_id` (approved, unless removing), and `tactical_call_sign` (null removes); returns the operation's whole plan, which `get_op` also carries as `tactical_call_signs` |
| `create_op`, `update_op` (idempotent), `add_op_location` | operations · admin | `Operations.create_operation_with_locations/2`, `update_operation/2`, `create_operation_location/1` |
| `delete_op`, `remove_op_location` (destructive, idempotent) | operations · admin | `Operations.delete_operation/1`, `delete_operation_location/1` |
| `list_pending_members`, `get_member` (read) | membership · admin | `Members.list_pending_members/0`, `get_member/1` + `list_audit_for_member/1` |
| `invite_member` (approves a pending member with that address instead) | membership · admin | `Members.invite_member/2` |
| `approve_member`, `transition_member` (the latter destructive) | membership · admin | `Members.transition_status/4` |
| `search_members` (read; replaced `list_members`) | member; a `status` other than `approved` additionally needs admin and the `emcomm:membership` scope | `Members.list_directory/1` (§30): `query`, `sort` (`name`, `call_sign`), `status`, `cursor`; returns `members`, `total_count`, `next_cursor`, paged in SQL |
| `get_my_profile` (read) | member · own profile | `Members.get_member/1`, plus the capability/course/certification lists |
| `update_my_profile` (idempotent) | member · approved profile | `Members.update_profile/2` |
| `list_assets`, `get_asset` (read) | member | `Assets.list_assets/1`, `get_asset/1`, `get_asset_by_public_id/1`, `Sightings.list_for_asset_member_view/1` |
| `create_asset`, `update_asset` (idempotent) | membership · admin | `Assets.create_asset/1`, `update_asset/2` |
| `list_catalog` (read; `kind` ∈ capability, course, certification) | member | `Capabilities.list_capabilities/1`, `Courses.list_courses/1`, `Certifications.list_certifications/1` |
| `create_catalog_item`, `update_catalog_item` (idempotent) | membership · admin | the matching `create_*`/`update_*` |
| `list_locations` (read), `create_location`, `update_location` (idempotent) | member / membership · admin | `Locations.*` |
| `list_documents` (read) | member | `Content.list_documents/1` |

The prompt-level `close_op` has no domain equivalent (operations are deleted, never closed), so `delete_op` mirrors the admin UI instead. `list_assets` and `list_catalog` return active items to members and accept `include_inactive` from admins only. `get_asset` returns the member projection of sightings even for admins; raw sighting telemetry is never returned through the connector. Member PII beyond what the same tier sees on the website is never returned: member-tier views omit street addresses and emergency contacts, and the only member email and coordinates they return are the directory's primary `email` and `home_location` in `search_members` (§30; the `qth_point` unrounded, where the web list rounds to four decimals) and check-in location snapshots; the administrator's `get_member` includes the address and emergency contact exactly as `/admin/members` does. `get_op` returns the operation with its `locations`, `attachments`, `rsvps`, `attendance`, and `tactical_call_signs` inline, unpaginated.

**Pending (features the web UI has that the connector does not, or that need a design).** File uploads, and downloads other than operation attachments (course evidence, task books, certificates, documents, asset images; operation attachments have `get_op_attachment_url`, §31) — each would need its own download tool; net control assignment, check-in editing other than the tactical call sign, check-out, listing past nets, renaming a net, and changing its keyword or operation; copying an operation, editing an existing operation location, attachment upload and deletion, and importing GPX waypoints as locations; a member's own capability, course, and certification records (`get_my_profile` reads them, `update_my_profile` cannot change them); deleting assets, catalog items, and catalog locations (the connector can only deactivate); the home-location fallback of nearest stations (§32); the admin sighting log and map; leadership position management; document and asset image management; account management (email addresses and merging §29, password, two-factor), which is deliberately browser-only; two context capabilities that have neither a tool nor a web UI (`Members.delete_member/1`, attendance with `source = admin`); Client ID Metadata Documents (Claude Code registers through DCR today and works; CIMD would avoid the per-connection DCR row); housekeeping of expired codes and tokens (`AuthorizationCodes.purge_expired/0` and `Tokens.purge_expired/0` exist but nothing schedules them yet — the `RetentionScrubber` is the natural home).

## 29. Multiple email addresses & account merge

**Addresses.** A user has one primary address (`users.email`, where account mail goes) and any number of additional ones (`users_emails`, §7.29). Any of them logs the user in (§9.2). The Account page (`/users/settings`, sudo) lists them in `#additional-emails` with Remove and Make primary on each row (`#remove-email-<id>`, `#make-primary-<id>`); making an address primary swaps it with the old primary, which stays as an additional address. The primary address cannot be removed.

**Proving ownership.** `#add_email_form` takes an address; `Accounts.deliver_additional_email_instructions/3` stores an `add_email` token (SHA-256-hashed, valid 24 hours, `sent_to` the new address) and mails the link `/users/settings/emails/:token` to that address. The page MUST answer identically — "A confirmation link has been sent to …" — whether or not the address belongs to another account; only the email differs (§27). One of the user's own addresses is refused with "is already one of your addresses". The link MUST only work from the session of the account that asked for it (`Accounts.fetch_email_claim/2`): opened by anyone else, including the holder of the address, it is invalid. Following it (`UserLive.EmailClaim`) adds an address nobody holds, spends the token, and flashes "<email> was added to your account."; an invalid, expired, or foreign link flashes "Email confirmation link is invalid or it has expired." Either lands on `/users/settings` when the login is within the 10-minute sudo window and on `/` otherwise. Removing an address flashes "<email> was removed from your account." and promoting one "<email> is now your primary address."

**Merging.** When the address belongs to another account — as its primary or an additional address — the link opens the merge review instead and the token is kept until the merge runs. The logged-in account is the *survivor*; the account holding the address is the *other*. `AccountMerge.plan/2` builds the review and `AccountMerge.merge/3` performs it in one transaction with both `users` rows locked:

- *Blocked*: an account with two-factor authentication on MUST NOT be absorbed (`#merge-blocked`, `{:error, :two_factor}`), because reading its mail would not have been enough to log in to it. The owner turns two-factor off on that account first (or an operator does, DEPLOY.md § Runbook).
- *Review* (`#merge-review`, `#merge-form`): when both accounts have a member profile, each detail of the other profile that differs is a checkbox (`#merge-item-<key>`) showing what would be brought over and what it replaces, grouped as profile details (`name`, `call_sign`, `license_class`, `qth` = address and map pin together, `emergency_contact` = its three fields together), capabilities, courses, and certifications. An item is ticked by default only when the survivor has nothing in its place. Only ticked items are applied, and keys the plan did not offer are ignored. A ticked course or certification moves the other profile's record and replaces the survivor's own record of it, whose uploaded files are purged after commit; records not ticked stay on the retired profile without their files.
- *Erased* from the retired profile when both accounts had one: the street address and map pin, the emergency contact, and every uploaded file it still holds (objects purged after commit). Its name and other history stay. The review says so (`#merge-erases`).
- *Always moved* to the survivor's profile: attendance, RSVPs, and planned tactical call signs (§7.31) (for each of the three, where both profiles have one for the same operation the survivor's stands), sightings, net check-ins, and nets started or controlled.
- *Inherited standing*: if the other profile is `approved` and the survivor's is not, the survivor's becomes `approved` (audit row, reason "Merged with <other email>"); the other profile's leadership positions follow when the surviving profile ends `approved` and are vacated otherwise; the survivor gains `is_admin` when the other account had it. The review lists each of these (`#merge-gains-approved`, `#merge-gains-positions`, `#merge-gains-admin`).
- *No profile on the survivor*: the other profile is re-pointed to the survivor as it is (`#merge-adopts-profile`; audit row with equal from/to status, reason "Moved from account <other email>") and there is nothing to review.
- *Authorship*: `membership_audit.actor_user_id`, `operations.created_by_id`, `operation_attachments.uploaded_by_id`, and `sightings.user_id` are re-pointed to the survivor.
- *Addresses*: every address of the other account becomes an additional address of the survivor.
- *Deactivation*: the other account's session and login tokens, recovery codes, OAuth tokens and authorization codes are deleted and its LiveViews disconnected; its password and admin flag are cleared (an inherited flag approves the surviving profile, with an audit row and no email); `deactivated_at` and `merged_into_id` are set; its primary address is replaced by `merged-user-<id>@deactivated.invalid`; its member profile, if it kept one, goes `inactive` (audit row, reason "Merged into <survivor email>"; no row when it was already `inactive`) and gives up its call sign when the survivor took it. The `users` row is kept. `Accounts.get_user_by_email/1`, session lookup, and magic-link lookup never return a deactivated user.

A completed merge flashes "The accounts were merged." and reloads `/`. A merge cannot be undone from the UI.

## 30. Member directory

`/app/directory` (`AppLive.Directory`, `:member` live_session) lets approved members and admins find one another. It lists **approved members only**; pending, rejected, and inactive members MUST never appear in the list or on the map.

**What it shows.** Name, call sign, the account's primary email address (a `mailto:` link; additional addresses, §29, are not shown), license class, positions held, and the home location (`qth_point`) as coordinates rounded to four decimal places, or "Not set". `Members.list_directory/1` and `Members.list_directory_locations/1` select only those columns, and of the account only `id` and `email`, so the street address, the emergency contact, and the rest of the `users` row never reach the page (§20); the directory MUST NOT be widened in the template alone.

**Search, order, and page live in the URL** (`q`, `order`, `page`; defaults are omitted), so a view can be linked to and survives a reload. `#directory-search-form` pushes `search` on change (debounced 300 ms) and on submit, which patches the URL and starts again from page 1.
- *Search* (`#directory-search`) matches letters contained in the name, the call sign, or the primary email address, case-insensitively (additional addresses, §29, are never searched, since a match would reveal one); `%`, `_`, and `\` are matched literally; the term is trimmed and capped at 100 characters.
- *Order* (`#directory-order`): `name` (default), `name-desc`, `call-sign`, `call-sign-desc`. Members without a call sign come last in both call-sign orders. An unknown value falls back to `name`. The id breaks ties in the direction of the sort, so the name orders read straight off `members_directory_name_index` (§7.2); the call-sign orders are served by a sort, since the unique call-sign index leaves out members without one.
- *Page*: 25 members a page. A page past the end shows the last page and anything that is not a positive integer shows the first. `#directory-pagination` (a `<nav>`, present only when there is more than one page) holds real links, `#directory-previous-page` and `#directory-next-page`, around `#directory-page` ("Page 2 of 3"); `#directory-count` (`role="status"`) reads "Showing 26 to 50 of 61 members."

**Map** (`#directory-map`, `static_map`, §12). One marker for every approved member who matches the search and has set a home location, titled "<call sign> — <name>" (the name alone without a call sign). The map follows the search but never the page: with no search it shows every approved member with a home location. `#directory-map-summary` says how many of the matching members are on it, and the list carries the same locations as text (§23).

When nobody matches, `#directory-empty` replaces the table and offers `#directory-clear-search`.

**MCP.** `search_members` (§28) is the same directory for Claude clients: the same search, the `name` and `call_sign` orders, and the same fields (`id`, `name`, `call_sign`, `email`, `license_class`, `positions`, `home_location`, `status`), 50 to a page with `total_count`. `Members.list_directory/1` takes a `:status` for it, which only an admin whose token carries `emcomm:membership` may set to anything but `approved`; the web directory never passes one.

## 31. GPX routes

Operations that follow a set course (a charity ride, a race, a parade) carry that course as GPX. A GPX file is an ordinary operation attachment (§9.12, §11) whose name ends in `.gpx` (any case); nothing else marks it, and no other format (KML, KMZ, FIT, TCX) is read.

**Parsing** (`McEmcomm.Gpx`, on `saxy`'s SAX parser). Reads `trk` and `rte` as routes and `wpt` as waypoints; elevation, timestamps, and extensions (heart rate, cadence, device data) are never read or stored. `trk`, `rte`, and `wpt` are read only as children of the `gpx` root. A track's `trkseg`s stay separate lines; a `rte` is one line; a line needs two points, and a `trk` or `rte` left with no line is dropped. Only a `name` directly under a `trk`, `rte`, or `wpt`, and a `desc` directly under a `wpt`, is used (trimmed; blank is none); a route's `desc` is not read. Points with a missing, malformed, or out-of-range `lat`/`lon` are skipped. Element prefixes and a byte-order mark are tolerated. Anything that is not well-formed XML with a `gpx` root is `{:error, :invalid_gpx}`. The file is untrusted: no DTD or external entity is processed and element names are compared as strings, never turned into atoms.

**Import** (`Operations.import_gpx/1`). Fetches the object with `Storage.get_object/1`, parses it, and in one transaction **replaces** the routes of that attachment: one `operation_routes` row (§7.30) per `trk`/`rte`, positioned after the operation's other routes, named from the file or, when unnamed, after the file (`course`, or `course 2` among several). `length_m` is `ST_Length` of the line as uploaded; the stored `path` is then simplified with `ST_Simplify` (tolerance 0.00005°, about 5 m), so a ride recorded once a second is a few hundred points on the map. Running it again for the same attachment yields the same routes. An unreadable object is `{:error, :unavailable}`; neither error touches existing routes. Routes are deleted with their attachment and copied with their operation (§9.12).

**Waypoints are offered, never imported on their own**, because some exporters write every turn as a waypoint. `import_gpx/1` returns them with usable names (unnamed ones are `Waypoint <n>`; repeats within a file become `Name (2)`); `Operations.import_waypoints/3` adds the chosen ones as `operation_locations` (§7.13) after the existing ones, with one geofence radius for the batch and the waypoint's `desc` as notes. A waypoint whose name the operation already uses is skipped (`on_conflict: :nothing` on `(operation_id, name)`), so importing a file twice adds nothing.

**Admin page** (`/admin/operations/:id/edit`). `#attachment-gpx-note` explains the above and warns that members download the file exactly as uploaded, sensor data included. Saving a `.gpx` attachment imports it at once; a browser that reports no content type for `.gpx` has it recorded, and presigned, as `application/gpx+xml` (any other untyped file as `application/octet-stream`). The flash says how many routes were drawn and waypoints found; a file that cannot be read or fetched stays a plain attachment and the flash says why. Each GPX attachment has `#read-gpx-<id>` ("Read GPX again") to repeat the import and get the waypoint list back. Routes are listed in `#operation-routes` (`#operation-route-<id>`: name, length in miles, source file; `#operation-routes-empty` when there are none).

When the file has waypoints, `#waypoint-import-form` lists them (`#waypoint-<index>`: name, coordinates, description) with a checkbox each (`#waypoint-<index>-checkbox`), all selected to begin with. The selection is held on the server (`phx-change`), so `#waypoints-select-all` and `#waypoints-select-none` work without JavaScript. A waypoint whose name is already a location is disabled and badged `#waypoint-<index>-taken`. `#waypoint-radius` (default 500, minimum 1) sets the geofence radius; `#waypoint-import-submit` adds the selection and closes the list; submitting with nothing selected or an unusable radius keeps the list and says so; `#waypoint-import-dismiss` ("Add none") closes it. The list lives in the LiveView only and is dropped when its attachment is deleted.

**Member page** (`/app/operations/:id`). The `static_map` (§12) is shown when the operation has a location or a route and draws each route in a color from a fixed six-color Okabe-Ito palette, cycling in route order (`MapHelpers.colored_routes/1`). `#operation-routes` lists the same routes in text, each with its color swatch, name, and length in miles, so color is never the only cue (§23). The GPX file itself is downloaded from Attachments like any other. **Routes are members-only for now:** the public operation page (`/operations/:id`) shows neither routes nor a map.

**MCP** (§28). `list_op_routes` and `get_op_attachment_url` are read tools for approved members; there is no upload tool.

## 32. Nearest stations

During an operation, net control needs to know who is closest to a place: which operator to send to a checkpoint, or who can reach an incident first. "Nearest to" ranks the **stations on the air** by how far they are from a place. It is a member-tier read (§3) and stores nothing.

**Who is ranked.** The open check-ins (`ended_at IS NULL`) of a net that carry a `location_point` (§7.17), wherever that position came from: an APRS report, an operation or catalog location, or a QTH snapshot. Guest call signs that match no member are ranked like anyone else. A call sign with more than one open check-in counts once, at its most recent one. While a net is on the air, members who are not on it are never ranked, and a member's home location is used only where a check-in already snapshotted it; the one exception is the operation page's fallback below, which ranks members by home location when no net is on the air. An ended net has no open check-ins, so it has no nearest stations and no "Nearest to" section.

**How.** `Net.nearest_stations/3` takes a net (or a list of nets), a point, and a limit (default 10) and makes one PostGIS query: straight-line distance by `ST_Distance` on geography (meters), nearest first, ties broken by call sign (§10). It returns the ranked `stations` (each the check-in with its member, and `distance_m`) and `unlocated_count`, the number of stations on the air that have no position and so could not be ranked. Distances are shown in statute miles to one decimal place (`MapHelpers.distance_label/1`). The distance is a straight line, not a driving distance, and the pages say so.

**Places.** `Net.nearest_target/2` resolves a place from the refs a check-in's location uses (§14): `default:<id>`, a catalog location, or `op:<id>`, a location of the operation the net is assigned to. An operation location of any other operation MUST NOT resolve.

**Net page** (`/app/net/:id`, live nets only). `#nearest-to` holds `#nearest-form`, whose select `#nearest-target` offers the assigned operation's locations, the catalog locations, and "Point on map…". Choosing the last reveals a `map_picker` (`#nearest-map`, with its coordinate form `#nearest-map-coordinates`, §12); the point belongs to that viewer's page and is never saved or broadcast. The answer is `#nearest-results`, an `aria-live="polite"` region that is on the page before anything is chosen so the answer is announced (§23): `#nearest-heading` names the place, `#nearest-stations` is an ordered list of `#nearest-station-<check-in id>` (the tactical call sign first when the station has one, §33, then call sign, member name, position label, distance), `#nearest-empty` replaces the list when no station has a position, and `#nearest-unlocated` gives the unranked count when it is not zero. The list is recomputed on every `{:checkin_added, _}`, `{:checkin_updated, _}`, and `{:session_updated, _}`, so a station that checks in, leaves, or moves over APRS is re-ranked without a reload. The chosen place is also a marker on `#net-map` (§14). A place that stops resolving (its operation was unassigned) clears the choice.

**Operation page** (`/app/operations/:id`). Each location (`#operation-location-<id>`) has a "Nearest stations" button (`#nearest-location-<id>`, `aria-expanded`) that opens the same list under the locations, one location at a time; pressing it again closes it. The stations ranked are those on **every net on the air that is assigned to the operation** (`Net.list_active_sessions_for_operation/1`), named and linked in `#nearest-nets`. **With no such net the page falls back to home locations**: `Members.nearest_members/2` ranks the approved members who have set a `qth_point` (§7.2) by `ST_Distance` from the location, nearest first, ties broken by name, 10 at most, loading only `id`, `name`, `call_sign`, and `qth_point` (the same reach as the directory, §30). `#nearest-heading` then says that no net is on the air and that these are home locations, the list is `#nearest-members` / `#nearest-member-<member id>` (call sign, name, "at QTH", distance), `#nearest-empty` says no member has set one, and `#nearest-unlocated` counts the approved members without one. The fallback is not live: it is recomputed when a location is chosen and when the operation's nets change, not when a member edits their profile. The net page and the MCP tool have no such fallback. The page follows `{:nets_changed, _}` (§14) to learn of a net starting, ending, or being assigned, and each such net's own topic for its check-ins, so the list is live here too. It reacts only to the reasons `:session_started`, `:session_ended`, and `:operation`, and ignores `{:session_updated, _}`: a renamed net keeps its old name in `#nearest-nets`, and names given by re-saving an unchanged assignment (§33) reach the list at the next check-in event. On this page `#nearest-to` wraps the results and is rendered only when the operation has locations; `#nearest-nets` shows while a location is chosen and a net is on the air.

**MCP** (§28). `nearest_stations` is a read tool for approved members: `net_id`, exactly one of `location_id` (an operation location of the net's operation), `default_location_id`, or `point`, and an optional `limit` (1–50, default 10). It returns the net, the `target`, the `stations` (a check-in plus `distance_m` and `distance_mi`), and `unlocated_count`. It answers an error for an ended net, for none or several targets, and for a location that does not resolve.

## 33. Tactical call signs

On a net, a station is often called by what it is doing rather than by who is operating it: "SAG1", "Rest Stop 2", "Net Control". A tactical call sign is that name. **Where a station has one, it is the primary name**: it leads in the roster, on the map, and in the answer to "who is nearest", and the operator's own call sign and name follow it where there is room. A station without one is named by its call sign, as before.

**Format.** Free text up to 32 characters, trimmed, inner whitespace collapsed, kept as typed, compared without regard to case (`McEmcomm.TacticalCallSign`; both columns are `citext`). A blank is no tactical call sign.

**On a net.** `net_checkins.tactical_call_sign` (§7.17) belongs to the check-in, so it is a snapshot like the location and stays in the log after the net ends. Any approved member may set it, as with every other net control (§14):

- at check-in (`#checkin-tactical`, or the `tactical_call_sign` of `Net.check_in/2`);
- afterwards, by editing the check-in (`#edit-checkin-tactical`; blank clears it), or with `Net.set_tactical_call_sign/3`, which finds the open check-in by call sign and answers `{:error, :not_on_net}` when there is none.

A tactical call sign names **one station on the air at a time**: giving a station one that another call sign's open check-in holds is refused with "is already in use on this net by <call sign>". The same call sign may hold it on more than one open check-in, and it is free again once its station leaves. The rule is enforced in the context, not by an index, because of that exception; it is checked when a tactical call sign is given or changed, not when a named check-in's call sign is corrected (§22).

**Carried over.** A check-in that is given none (including one made from an APRS report) takes the tactical call sign of that call sign's most recent stint on the same net, and failing that the one planned for the matched member on the net's operation. A carried-over name that another station has since taken is dropped, never refused, so a check-in cannot fail on a name nobody typed. Assigning a net to an operation (`Net.assign_operation/2`) gives the plan's names to the planned members already on the air who have none, oldest check-in first, skipping a name another station holds; saving the same assignment again does it again, and clearing the assignment removes no names.

**Planned on an operation.** `operation_tactical_call_signs` (§7.31) holds one tactical call sign per member per operation, each naming one member. Administrators manage the plan on `/admin/operations/:id/edit`: `#tactical-form` (member select `#tactical-member` over approved members, `#tactical-call-sign`) assigns or replaces through `Operations.set_tactical_call_sign/3`, and each row `#tactical-call-sign-<id>` in `#tactical-call-signs` has a Remove button (`#remove-tactical-<id>`); `#tactical-call-signs-empty` shows when there are none. A blank name removes the member's entry (`{:ok, nil}`); a name another member holds on the operation is refused with "is already assigned on this operation"; the form requires both fields and otherwise flashes "Choose a member and enter a tactical call sign." The plan is the default a check-in starts from, nothing more: net control may give a different name on the air, and **changing the plan does not rename a station that is already on the air**. Copying an operation does not copy its plan.

**Where it shows.**

- Net page: the roster's Station column leads with `#checkin-tactical-<check-in id>` and follows with the call sign; map markers are titled "<tactical> (<call sign>) — <location name>" (the call sign alone leads when there is no tactical call sign, and the suffix is dropped when the check-in has no location name); the Edit and Leave buttons are labelled the same way.
- Nearest stations (§32): `#nearest-station-tactical-<check-in id>` leads each ranked station on the net page and the operation page. The operation page's home-location fallback names a member by the operation's plan (`#nearest-member-tactical-<member id>`).
- Member operation page: the plan is listed in `#tactical-call-signs` / `#tactical-call-sign-<id>` (hidden when empty), and an RSVP from a planned member carries `#rsvp-tactical-<rsvp id>`.
- MCP (§28): every check-in, including those `nearest_stations` returns, has `tactical_call_sign` (null when none), so an assistant asked "who is closest to checkpoint alpha" answers "SAG1". `add_checkin` accepts one, `set_net_tactical_call_sign` sets or clears one on the air, `get_op` returns the plan as `tactical_call_signs`, and `set_op_tactical_call_sign` (admin) edits it.

## Appendix A — Template baseline

The project was cloned from the `geowa4/base-phoenix` template, which provided: Elixir 1.20 / OTP 28; Bandit; Ecto + PostgreSQL 17; `phx.gen.auth` with magic-link and password authentication using Argon2id; Resend/Swoosh for outbound email plus a signature-verified inbound webhook (its `/inbox` demo LiveView has since been removed); health endpoints and a readiness probe; Prometheus metrics on a private port via PromEx; OpenTelemetry for Phoenix, LiveView, Bandit, and Ecto; JSON logs with trace correlation; the five-layer `mix precommit` gate; Dialyzer in CI; a blue-green deployment with a release migrator (since replaced by the manual DigitalOcean stage, §16); `AGENTS.md` / `CLAUDE.md` / `GEMINI.md` and `usage_rules` sync; Tidewave MCP in development; `mise.toml`; a self-deleting rename task; cloud dev VM tasks (since removed); and a default branch of `trunk`.

Template-managed dependency pins, the `precommit` alias steps, `config/runtime.exs` variable names, stage health-check and release settings (DEPLOY.md), and CI workflow definitions were reconciled with this specification during the Foundation stage and now govern wherever this specification is silent.

## Appendix B — Verified versions & sources

**Certifications.** CISA "Communications Unit Training Resources" and "Communications Unit" pages (COML/COMT/AUXCOMM curriculum, courses + Position Task Books); CISA AUXCOMM PTB PDF; NYS DHSES COMU program.
**Platform.** Request-headers reference (`CF-Connecting-IP`, `X-Forwarded-For`, as read by the app); PostgreSQL 18 with PostGIS docs; ReqS3 hexdocs (`presign_form/1`, `presign_url/1`, `AWS_*` env vars, `allow_upload` external example); eqrcode hexdocs; nimble_totp; the `aprs` package (Mic-E and compressed decoding); Phoenix 1.8 / LiveView 1.2 (colocated hooks and CSS; `longpoll` option); Leaflet 1.9.4 (last stable 1.x, BSD-2-Clause); `postgis/postgis:18-3.7` and `18-3.7-alpine` Docker Hub tags; adobe/s3mock README (no signature validation, no POST policy conditions); GHSA-628h-q48j-jr6q / CVE-2026-32689 (LiveView long-poll).
**MCP connector.** MCP specification revision 2026-07-28 (changelog; basic overview `_meta` and error-code policy; versioning; Streamable HTTP transport incl. request-metadata headers, `HeaderMismatch` `-32020`, `UnsupportedProtocolVersion` `-32022` with `data.supported`/`requested`, 405 for GET/DELETE; `server/discover`; tools with `ttlMs`/`cacheScope`; pagination; caching; authorization, authorization-server discovery, client registration incl. loopback redirect rules); the 2026-07-28 release post (SEP-2575 stateless core and `server/discover`, SEP-2567 session removal, SEP-2549 cacheable results, SEP-2243 request headers); Claude docs — building custom connectors, the authentication reference (hosted callback `https://claude.ai/api/mcp/auth_callback`, Claude Code loopback `http://localhost/callback` and `http://127.0.0.1/callback` with the port ignored, DCR/CIMD selection, PKCE S256 required, form-encoded token endpoint, refresh on 401 with rotation, `invalid_grant` on dead refresh tokens, `invalid_client` handling, 10 s OAuth endpoint budget) and the pre-submission checklist (separate read/write tools, `title` and hints on every tool, names ≤ 64 characters, actionable errors); MCP Inspector docs (Node ≥ 22.19.0, `--server-url … --transport http`, `--cli`). RFC 6749, 6750, 7009, 7591, 7636, 8252, 8414, 8707, 9207, 9728. All checked 2026-09-05.
**Web platform.** MDN Geolocation API (secure context; coordinates fields); MDN User-Agent Client Hints (`Sec-CH-UA*` low-entropy hints; Safari/Firefox do not implement — keep the raw UA fallback); MDN `<dialog>`/`showModal()`, `<details>`, `popover`, `aria-pressed`, `role="switch"`, `prefers-reduced-motion`; WAI-ARIA Authoring Practices (dialog, disclosure, switch, live regions); OSMF Nominatim Usage Policy and Tile Usage Policy; APRS-IS server-side filter reference (`r/`, `b/` terms; login line format; line length limits of aprsc/javAPRSSrvr).
**Organization.** MonroeCountyEmcomm groups.io (501(c)(3); repeater listings; fourth-Thursday meetings except Jul/Aug/Dec); RARA repeater listing rochesterham.org (146.610/146.010 PL 110.9 W2ARM Cobbs Hill, Monroe County RACES Primary); RepeaterBook ID 36-7183 (Thu 19:00 net); RadioReference Wiki Monroe County (NY) (146.610 N2MPE PL 110.9); monroecountyemcomm.org (former Hugo site, retained locally as content reference). Leadership confirmed on 2026-09-04: the primary repeater is W2ARM (formerly N2MPE) on 146.610 MHz, -0.6 MHz offset, PL 110.9 Hz; the 70 cm repeater is W2ARM on 444.450 MHz, +5 MHz offset, PL 110.9 Hz; the weekly net is Thursday 7:00 PM local; meetings are the fourth Thursday except July, August, and December.

## Appendix C — Test contract: element ids, client events, PubSub

The test suite, the JS hooks, and `aria-*` references rely on these ids (most are asserted by tests; a few are only referenced); renaming one is a contract change and MUST update every reference.

**Components** (derived ids): `#<modal id>-title`, `#<input id>-error-<n>`, `#<password input id>-toggle`, `#<map picker id>-coordinates`, `#flash-<kind>` (`#flash-info`, `#flash-error`).

**Layout**: `#skip-to-content`, `#main-content`, `#nav-home`, `#mobile-nav-home`, `#nav-admin`, `#mobile-nav-admin`, `#mobile-menu`, `#mobile-menu-button`, `#user-menu`, `#user-menu-button`, `#user-menu-portal`, `#user-menu-profile`, `#user-menu-settings`, `#user-menu-log-out`, `#mobile-menu-profile`, `#mobile-menu-settings`, `#mobile-menu-log-out`, `#theme-toggle`, `#mobile-theme-toggle`, `#site-footer`, `#header-emblem`, `#header-brand`, `#flash-group`, `#client-error`, `#server-error`.
**Public**: `#leadership-list`, `#position-<id>`, `#weekly-net`, `#repeaters`, `#social-links`, `#drive-folder-link`, `#members-only-note`, `#copy-ics-btn`, `#copy-ics-status`, `#member-operations-link`, `#hero-logo`.
**Auth**: `#registration_form`, `#login_form`, `#login_form_magic`, `#login_form_magic_email`, `#login_form_password`, `#local-mail-notice`, `#confirmation_form`, `#email_form`, `#password_form`, `#user_current_password`, `#user_password`, `#user_password-toggle`, `#user_current_password-toggle`, `#user_password_confirmation-toggle`, `#settings-two-factor-link`, `#settings-two-factor-status`, `#two-factor-status`, `#two-factor-begin`, `#two-factor-cancel`, `#two-factor-qr`, `#two-factor-secret`, `#two_factor_confirm_form`, `#two-factor-recovery-codes`, `#two-factor-recovery-codes-done`, `#recovery-code-<n>`, `#two-factor-recovery-count`, `#two-factor-regenerate`, `#two-factor-disable`, `#two_factor_form`, `#user_code`, `#two-factor-use-recovery`, `#two-factor-use-totp`, `#two-factor-enabled`, `#two-factor-enrolling`, `#two-factor-disabled`, `#two-factor-back`, `#settings-two-factor`, `#additional-emails`, `#primary-email`, `#user-emails`, `#user-emails-empty`, `#user_emails-<id>`, `#make-primary-<id>`, `#remove-email-<id>`, `#add_email_form`, `#merge-review`, `#merge-blocked`, `#merge-other-email`, `#merge-effects`, `#merge-adopts-profile`, `#merge-erases`, `#merge-gains-approved`, `#merge-gains-positions`, `#merge-gains-admin`, `#merge-form`, `#merge-group-<group>`, `#merge-item-<key>` (`:` in a key rendered as `-`), `#merge-no-items`, `#merge-submit`, `#merge-cancel`, `#merge-back`.
**Member directory**: `#dashboard-directory`, `#directory-search-form`, `#directory-search`, `#directory-order`, `#directory-map`, `#directory-map-summary`, `#directory-count`, `#directory-empty`, `#directory-clear-search`, `#directory-members`, `#directory-member-<id>`, `#directory-pagination`, `#directory-previous-page`, `#directory-page`, `#directory-next-page`.
**Profile**: `#profile-form`, `#emergency-contact`, `#qth-location`, `#qth-map`, `#qth-map-coordinates`, `#capabilities-section`, `#capability-<id>`, `#capability-name-<id>`, `#capability-description-<id>`, `#courses-section`, `#course-form-<id>`, `#course-completed-on-<id>`, `#certifications-section`, `#certification-form-<id>`, `#certification-issued-on-<id>`, `#capabilities-empty`, `#courses-empty`, `#certifications-empty`.
**Admin**: `#pending-members-section`, `#pending-members`, `#pending-members-<id>`, `#pending-members-empty`, `#members`, `#members-<id>`, `#positions-form-<id>`, `#positions-popover-<id>`, `#emergency-contact-<id>`, `#reason-modal`, `#reason-form`, `#audit-modal`, `#invite-member`, `#invite-modal`, `#invite-form`, `#position-modal`, `#position-form`, `#position-row-<id>`, `#positions-rows`, `#positions-reorder-help`, `#move-up-<id>`, `#move-down-<id>`, `#change-holder-<id>`, `#holder-modal`, `#holder-search-form`, `#holder-results`, `#holder-results-region`, `#capability-form`, `#course-form`, `#certification-form`, `#asset-form`, `#document-form`, `#default-location-form`, `#default-location-map`, `#default-location-map-coordinates`, `#default-location-pending-point`, `#operation-form`, `#location-form`, `#location-map`, `#location-map-coordinates`, `#location-pending-point`, `#attachment-form`, `#attachment-description`, `#operations`, `#copy-operation`, `#copy-operation-<id>`, `#copy-source-note`, `#copy-locations`, `#copy-attachments`, `#qr-code`, `#capabilities`, `#courses`, `#certifications`, `#default-locations`, `#documents`.
**Inventory, operations, and sightings**: `#assets`, `#sightings`, `#asset-map`, `#map-filter`, `#map-filter-mode`, `#map-filter-since`, `#operation-map`, `#operation-routes`, `#operation-route-<id>`, `#operation-routes-empty`, `#operation-locations-empty`, `#attachment-gpx-note`, `#read-gpx-<id>`, `#waypoint-import-form`, `#waypoint-import-list`, `#waypoint-<index>`, `#waypoint-<index>-checkbox`, `#waypoint-<index>-taken`, `#waypoints-select-all`, `#waypoints-select-none`, `#waypoint-radius`, `#waypoint-import-submit`, `#waypoint-import-dismiss`, `#rsvp-counts`, `#rsvp-count-yes`, `#rsvp-count-maybe`, `#rsvp-count-no`, `#rsvp-form`, `#rsvp-submit`, `#rsvp-status`, `#rsvp-closed`, `#rsvps`, `#rsvp-<id>`, `#rsvps-empty`, `#sighting-client`, `#sighting-form`, `#sighting-submitted`.
**OAuth consent**: `#consent-granted`, `#consent-withheld`, `#consent-no-access`, `#consent-redirect-host`, `#consent-approve`, `#consent-deny`, `#consent-error`.
**Nets**: `#start-net-form`, `#start-net-aprs-keyword`, `#start-net-operation`, `#checkin-form`, `#checkins`, `#checkin-row-<id>`, `#checkin-aprs-<id>`, `#checkout-checkin-<id>`, `#edit-checkin-<id>`, `#edit-checkin-form`, `#edit-checkin-modal`, `#edit-checkin-location`, `#checkin-location`, `#net-map`, `#net-control`, `#take-net-control`, `#vacate-net-control`, `#change-net-control`, `#ncs-modal`, `#ncs-search-form`, `#ncs-results`, `#ncs-results-region`, `#net-operation`, `#edit-net-operation`, `#net-operation-form`, `#net-operation-select`, `#net-name-form`, `#edit-net-name`, `#net-aprs-keyword`, `#edit-net-aprs-keyword`, `#net-aprs-keyword-form`, `#net-aprs-keyword-input`, `#edit-checkin-call-sign`, `#edit-checkin-notes`.
**Tactical call signs** (§33): `#checkin-tactical`, `#edit-checkin-tactical`, `#checkin-tactical-<id>`, `#nearest-station-tactical-<id>`, `#nearest-member-tactical-<id>`, `#tactical-form`, `#tactical-member`, `#tactical-call-sign`, `#tactical-call-signs`, `#tactical-call-sign-<id>`, `#tactical-call-signs-empty`, `#remove-tactical-<id>`, `#rsvp-tactical-<id>`.
**Nearest stations** (§32): `#nearest-to`, `#nearest-to-heading`, `#nearest-form`, `#nearest-target`, `#nearest-point`, `#nearest-map`, `#nearest-map-coordinates`, `#nearest-results`, `#nearest-heading`, `#nearest-stations`, `#nearest-station-<id>`, `#nearest-empty`, `#nearest-unlocated`, `#operation-locations`, `#operation-location-<id>`, `#nearest-location-<id>`, `#nearest-members`, `#nearest-member-<id>`, `#nearest-nets`.

**Client → server events** (the ones that change or fetch something; the conventional `new` / `edit` / `cancel` / `validate` / `save` / `delete` of the CRUD forms and the open/close toggles of modals and inline editors are not listed): `client_env`, `geolocation`, `geolocation_denied`, `submit` (sighting); `point_selected`, `set_point` / `set_qth_point` (map pickers); `reorder`, `move`, `search_members`, `assign_holder`, `vacate_holder` (positions); `toggle_capability`, `validate_course`, `save_course`, `validate_certification`, `save_certification` (profile); `start_session`, `check_in`, `check_out`, `edit_checkin`, `update_checkin`, `take_net_control`, `vacate_net_control`, `search_ncs`, `assign_net_control`, `assign_operation`, `rename_session`, `update_aprs_keyword`, `end_session` (nets); `nearest_target`, `nearest_set_point`, `nearest` (nearest stations); `download` (resources), `download_attachment`, `rsvp`, `mark_attendance` (operations); `add_location`, `delete_location`, `save_attachment`, `delete_attachment` (admin operations); `read_gpx`, `select_waypoints`, `select_all_waypoints`, `select_no_waypoints`, `import_waypoints`, `dismiss_waypoints` (GPX, §31); `set_tactical`, `remove_tactical` (tactical plan, §33); `filter_map`, `show_qr` (inventory); `approve`, `reopen`, `do_transition`, `invite`, `update_positions` (admin members); `toggle_active` (documents); `approve`, `deny` (OAuth consent); `submit_magic`, `submit_password` (login); `update_email`, `update_password`, `validate_add_email`, `add_email`, `remove_email`, `make_primary` (account); `begin_enrollment`, `cancel_enrollment`, `confirm_enrollment`, `dismiss_recovery_codes`, `regenerate_recovery_codes`, `disable`, `use_recovery`, `use_totp` (two-factor); `merge` (merge review); `search` (member directory). The `Modal` hook pushes whatever event its `data-on-close` names. **Server → client events**: `checkin_saved`, `picker:set_point`. **Connect params**: `_csrf_token`, `tz_offset_minutes`.

**PubSub**: see §14.
