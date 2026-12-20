---
type: operations
title: Privacy and Retention
description: How member PII and sighting telemetry (recorded against the authenticated user_id, with raw unparsed user agent) are partitioned between public, member and admin audiences, how the hourly RetentionScrubber nulls raw sighting telemetry after 90 days, what Members.delete_member/1 cascades, how the member directory restricts columns, and which logging redaction rules apply.
tags: [privacy, retention, sightings, member-deletion, directory, logging, redaction, operations]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-20T23:50:05.766Z
sources:
  - id: openwiki-source-623d21656e31ebf3d3869697
    resource: repo://config/runtime.exs
  - id: openwiki-source-f317ee207e1653d2033c81a4
    resource: repo://CONTRIBUTING.md
  - id: openwiki-source-1a6effb048d19cdd34576d31
    resource: repo://DEPLOY.md
  - id: openwiki-source-23b10bb375ab1f820f00d366
    resource: repo://lib/mc_emcomm_web/live/inventory_live/show.ex
  - id: openwiki-source-01224e938b97f40f4529497b
    resource: repo://lib/mc_emcomm_web/live/user_live/login.ex
  - id: openwiki-source-f3d4fa9331c605b80166ae1c
    resource: repo://lib/mc_emcomm_web/plugs/trace_context.ex
  - id: openwiki-source-416a374992ad94204d3db054
    resource: repo://lib/mc_emcomm/accounts/user.ex
  - id: openwiki-source-8db048b7a0a03f19039a1932
    resource: repo://lib/mc_emcomm/application.ex
  - id: openwiki-source-d633b8aae5bda6a6bd226f73
    resource: repo://lib/mc_emcomm/mcp/tools/get_asset.ex
  - id: openwiki-source-68120bc981fe8db39036d319
    resource: repo://lib/mc_emcomm/members.ex
  - id: openwiki-source-3aad381675b0d41e4e466c54
    resource: repo://lib/mc_emcomm/oauth/token.ex
  - id: openwiki-source-954495f7a92f7ea3e08d6185
    resource: repo://lib/mc_emcomm/retention_scrubber.ex
  - id: openwiki-source-ed000add9b11fc12a00da059
    resource: repo://lib/mc_emcomm/sightings.ex
  - id: openwiki-source-9b18d8cf170ebb0edfb9d94f
    resource: repo://lib/mc_emcomm/sightings/sighting.ex
  - id: openwiki-source-576ccf87137431d982546b3e
    resource: repo://priv/repo/migrations/20260831000000_create_initial_schema.exs
  - id: openwiki-source-0fa352ea82da8a08e44121e4
    resource: repo://priv/repo/migrations/20260908185657_create_operation_rsvps.exs
  - id: openwiki-source-e8e7bc06b6ca32c016c55dcc
    resource: repo://priv/repo/migrations/20261129210509_record_user_on_sightings.exs
  - id: openwiki-source-e6927223de2c28ec0bfbe2c9
    resource: repo://priv/repo/migrations/20261130052333_add_tactical_call_signs.exs
  - id: openwiki-source-c193d40a6466211099cf8338
    resource: repo://SPEC.md
  - id: openwiki-source-850a1c73d2ccd98a22ae6e83
    resource: repo://test/mc_emcomm/members_delete_test.exs
  - id: openwiki-source-20f7d70514d3a175873cd714
    resource: repo://test/mc_emcomm/members/directory_test.exs
  - id: openwiki-source-e4ed56ee732f6bf5a283213c
    resource: repo://test/mc_emcomm/retention_scrubber_test.exs
  - id: openwiki-source-7bbc4f28fcea57caa3163138
    resource: repo://test/mc_emcomm/sightings_test.exs
generated: { by: "claude-code", at: "2026-12-20T23:50:05.766Z" }
---

# Privacy and Retention

This page is the operator and contributor view of what data each audience can see and how long raw data lives. The rules originate in SPEC.md §20 and the "Privacy & retention" section of `CONTRIBUTING.md`. They are enforced mainly in the data layer (`McEmcomm.Sightings`, `McEmcomm.Members`) rather than only in templates, so a new UI or MCP tool that reuses those query functions inherits the protection.

Related pages: [Geofencing and Sightings](../concepts/geofencing-and-sightings.md) (how sightings are recorded), [Membership and Accounts](../concepts/membership-and-accounts.md), [Permissions and Tiers](../concepts/permissions-and-tiers.md), [Security Hardening and Invariants](../concepts/security-hardening.md), and [Data Model and Persistence](../architecture/data-model-and-persistence.md).

## Audience matrix

| Data | Public routes | Approved members | Admins |
|---|---|---|---|
| Name and call sign of approved leadership position holders | Yes (About page) | Yes | Yes |
| Any other member PII (call signs, addresses, QTH points) | Never | Only the directory subset below | Yes |
| Directory subset: name, call sign, primary email, license class, positions, home location (QTH point) | No | Yes | Yes |
| Street address, additional email addresses, training records, membership status history | No | Own only | Yes |
| Emergency contacts | No | Own only | Yes |
| Sighting submission fields (call sign, note, claimed responsibility, verified, operation link) | No | Yes | Yes |
| Sighting identity/visit (including the account that made the scan), client-environment and geolocation columns | No | No | Yes |

The rule that member PII never renders on public routes is a hard invariant (SPEC.md §20). Everything above the directory subset stays with the member and administrators.

## Sighting telemetry: query-layer gating

A sighting is built up across three update points (HTTP visit, socket connect/geolocation, form submit). The visit and geolocation steps capture `remote_ip`, `user_agent`, the `sec_ch_ua*` client hints, `accept_language`, `referer`, and the geolocation group (`point`, `accuracy`, `altitude`, `heading`, `speed`). Those are admin-only.

**Who made the sighting.** The sighting page is behind login, so `Sightings.record_visit/2` takes the authenticated `%User{}` and sets `sightings.user_id` itself; `Sighting.visit_changeset/2` does not cast `user_id`, so a request cannot choose it. An anonymous scan is redirected to log in and records nothing. The `user_id` foreign key is `on_delete: :nilify_all` (migration `20261129210509_record_user_on_sightings`), so the column is null only for rows that predate the login requirement or whose account was later deleted. It is identity data: it appears in the admin view (`preload([:user, :member])`) and is not in the member projection.

**No user-agent parsing.** `user_agent` and the `sec_ch_ua*` hints are stored raw and never parsed. The same migration dropped the previously derived browser/OS/device columns, and the `ua_inspector` dependency and crawler detection were removed (SPEC.md §7.11, §9.1). There is nothing derived from the user agent to scrub or to keep, so retention only has to null the raw columns. A typed call sign on the sighting form is display text and never links a member; `member_id` comes from the logged-in account's own profile.

`McEmcomm.Sightings` exposes two projections:

- `list_for_asset_member_view/1` selects an explicit allow-list (`@member_view_fields`: id, asset, submitted_at, call sign, member link, claimed responsibility, note, verified, operation/location links, timestamps) and only rows with a non-null `submitted_at`. The raw columns are never selected, so they never leave the database for a member.
- `list_for_asset_admin_view/1` returns whole rows.

Callers choose the projection by role: `McEmcommWeb.InventoryLive.Show` picks the admin view only when `Scope.admin?/1` is true (and builds map markers only for admins), and the MCP `get_asset` tool uses the member view. When adding another consumer of sightings, use the member projection unless the audience is administrators; filtering in the template alone is not the contract.

## Retention scrub

```mermaid
flowchart TD
    A["RetentionScrubber init: schedule :scrub"] --> B["handle_info :scrub"]
    B --> C["read :sighting_raw_retention_days"]
    C --> D["cutoff = now minus N days"]
    D --> E["Sightings.scrub_before(cutoff)"]
    E --> F["rows with visited_at before cutoff and scrubbed_at null"]
    F --> G["Sighting.scrub_changeset: null raw columns, set scrubbed_at"]
    B --> H["reschedule after interval"]
```

Caption: one hourly scrub cycle of `McEmcomm.RetentionScrubber`.

**Mechanism.** `McEmcomm.RetentionScrubber` is a supervised GenServer that arms `Process.send_after(self(), :scrub, interval)` in `init/1` and re-arms it after every run. The default interval is one hour (`@interval_ms`), overridable through the `:interval_ms` start option. It is deliberately not Oban or any job framework (SPEC non-goal); periodic work in this app is a GenServer on a timer.

**Policy.** Each run reads `:sighting_raw_retention_days` via `Application.fetch_env!`, fed by `MC_EMCOMM_SIGHTING_RAW_RETENTION_DAYS` in `config/runtime.exs` (default `90`), computes a UTC cutoff, logs `Scrubbing sighting telemetry visited before <ISO8601 cutoff>`, and calls `Sightings.scrub_before/1`.

**What gets scrubbed.** `scrub_before/1` loads sightings with `visited_at < cutoff` and `scrubbed_at` null, and applies `Sighting.scrub_changeset/1` to each row individually. The changeset nulls `remote_ip`, `user_agent`, `sec_ch_ua`, `sec_ch_ua_platform`, `sec_ch_ua_mobile`, `accept_language`, `referer`, `point`, `accuracy`, `altitude`, `heading`, `speed`, and stamps `scrubbed_at`. It intentionally keeps:

- `user_id` (the account that made the scan; the sighting page requires login), `session_token` and `fly_region`,
- the client environment (timezone, screen, languages, connection type, touch),
- `geo_denied` and all timestamps (`visited_at`, `connected_at`, `located_at`),
- the whole submission group (call sign, note, claimed responsibility, verified, member/operation links).

Because the filter requires `scrubbed_at` to be null, the scrub is idempotent: scrubbed rows are not revisited. Note that the cutoff is based on `visited_at`, not `submitted_at`, so a submission made late still has its raw telemetry removed on the visit-time schedule. The scrub runs row by row and ignores individual update results, so a failing row does not stop the others or crash the process.

**Operational notes.**
- `McEmcomm.Application` starts the scrubber only when `:start_retention_scrubber` is not false. Test config disables it so a timer-driven scrub from an unowned process cannot race the SQL sandbox; tests call `Sightings.scrub_before/1` directly or start their own instance and `Ecto.Adapters.SQL.Sandbox.allow/3` it.
- Lowering the retention-days value applies retroactively on the next hourly tick; raising it cannot restore already-scrubbed data.
- Production needs at least one machine always running (`min_machines_running = 1`) so the timer process is not stopped with auto-stop machines.
- Other housekeeping (expired OAuth authorization codes and tokens) is **not** done by the scrubber; see the OAuth page's note that purge functions exist but are unscheduled.

**Tests.** `test/mc_emcomm/sightings_test.exs` ("scrub_before/1 — retention") checks that an old sighting loses `remote_ip`, `user_agent` and `point`, gets `scrubbed_at`, keeps `call_sign`, and that a recent sighting is untouched. `test/mc_emcomm/retention_scrubber_test.exs` is only a liveness test: it starts the server with a 24-hour interval, sends `:scrub`, and asserts the process survives.

## Member deletion cascade

`McEmcomm.Members.delete_member/1` removes a member profile (not the account) and relies on foreign-key `on_delete` actions for most of the cascade.

```mermaid
flowchart TD
    A["delete_member(member)"] --> C["Repo.delete members row"]
    C -->|"started a net session"| D["error has_started_net_sessions"]
    C -->|"ok"| B["delete_unreferenced: delete bucket objects"]
    C -->|"ok"| E["FK actions run"]
    E --> F["delete_all: audit rows, positions, capabilities, courses, certifications, RSVPs, attendance"]
    E --> G["nilify: sightings.member_id, net_checkins.member_id, net_control_member_id"]
    E --> H["users row untouched"]
```

Caption: order of effects in `Members.delete_member/1`.

Step by step:

1. **Read the file keys first.** `delete_member/1` loads the member's course and certification records before the delete, because the cascade removes them. Their `evidence_key`, `task_book_key` and `certificate_key` values are kept for step 3.
2. **Delete the `members` row** with `no_assoc_constraint(:started_net_sessions)`. `net_sessions.started_by_member_id` is `on_delete: :nothing`, so a member who started any net cannot be deleted: the function returns `{:error, :has_started_net_sessions}` and keeps net history intact. Any other changeset failure is returned as `{:error, changeset}`.
3. **Purge uploads after a successful delete.** Only when step 2 succeeds, the kept keys go to `Storage.delete_unreferenced/3` with no remaining records, which calls `McEmcomm.Storage.delete_object/1` (a presigned DELETE against the S3-compatible bucket, DigitalOcean Spaces on stage) for each key. Nothing is deleted when the row delete is refused.
4. **Database FKs do the rest** (initial migration `20260831000000_create_initial_schema.exs`):
   - `delete_all`: `membership_audit` rows about the member, `member_positions`, member capability/course/certification join rows, `operation_attendance`, and (later migrations) `operation_rsvps` and the member's planned `operation_tactical_call_signs`.
   - `nilify_all`: `sightings.member_id` (the sighting and its submitted call sign remain; `sightings.user_id` is unaffected because the account stays), `net_checkins.member_id` (the `call_sign` and `tactical_call_sign` text remain), and `net_sessions.net_control_member_id` (net control is vacated).
5. **The `users` account is untouched.** `membership_audit.actor_user_id` is `on_delete: :nothing` and must keep resolving for audit rows the person wrote about *other* members.

Things to know before changing this:

- Uploads are purged only after the row delete succeeds, so a refused deletion (member started a net) leaves the member's files in place, and the course and certification rows still point at them.
- The purge is not transactional with the delete. The row is already gone when `Req.delete!` runs, so a transport failure there raises after the database change and can leave orphaned objects. Nothing retries it.
- The web admin UI and the MCP connector do not currently expose member deletion (SPEC.md lists it as pending for the connector); the function is the domain entry point for callers such as release tasks or future admin screens.

**Tests.** `test/mc_emcomm/members_delete_test.exs` covers three cases: the full cascade (three storage deletions, join rows gone, sighting and check-in de-linked with `call_sign` preserved, audit rows gone, member gone, user retained); refusal with `:has_started_net_sessions`; and deletion of a net-control holder nulling `net_control_member_id`.

## Directory column restrictions

The approved-member directory (SPEC §30; web and MCP `search_members`) is built so that nothing beyond the directory fields can reach the page, by selecting columns in the query instead of trimming later (`McEmcomm.Members.list_directory/1`):

- Rows are `struct(m, @directory_fields)` with fields `id, user_id, name, call_sign, license_class, qth_point, status`. Street address (`qth_address`), emergency contact fields and the like arrive as `nil`.
- The preloaded `user` is `struct(u, [:id, :email])`, so `hashed_password`, `totp_secret`, `is_admin` are `nil`.
- Positions are preloaded in sort order.
- Only the `:approved` status is listed by default. Other statuses (`:pending`, `:rejected`, `:inactive`) are available through `:status` for admin tools, and the docs say the caller must have checked admin rights; the function does not authorize.
- Search matches the name, call sign and **primary** email only, case-insensitively, trimmed and truncated to 100 characters, with `%`, `_` and `\` escaped so wildcards are literal. Additional email addresses (§29) are not searched, because a match would reveal one.
- `list_directory_locations/1` serves the directory map for approved members who have a QTH point and returns just `id, name, call_sign, qth_point`.
- Paging clamps out-of-range pages to the last page (default 25 per page); unknown sort or direction values fall back to name ascending.

`test/mc_emcomm/members/directory_test.exs` pins these behaviors: approved-only default, `qth_address` and emergency contact fields nil, no password hash/TOTP secret/admin flag on the user, a hidden alias email not being searchable, and wildcard literalness.

## Logging and redaction rules

- **Ecto redaction.** Secret-bearing schema fields are `redact: true` so they print as `**redacted**` in inspect output and logs: `users.password`, `current_password`, `hashed_password`, `totp_secret`, recovery codes' `hashed_code`, and OAuth `hashed_code`, `hashed_secret` and `hashed_token`. Add `redact: true` to any new credential or token column.
- **Stored hashed.** OAuth tokens, codes and client secrets, and recovery codes are persisted as SHA-256 digests; raw values are returned once. Per `CONTRIBUTING.md`, tokens never appear in logs.
- **JSON logs with correlation only.** `config/runtime.exs` configures `LoggerJSON.Formatters.Basic` with metadata `[:request_id, :trace_id, :span_id]`; `McEmcommWeb.Plugs.TraceContext` copies the OpenTelemetry ids into `Logger.metadata`. Other request data is not attached to log lines by default, and there is no separate parameter-filtering configuration in the repo, so avoid putting PII or secrets into log messages or metadata.
- **Identify by id, not address.** Delivery-failure logs in the login, registration and settings LiveViews reference `user #{user.id}` and the error reason rather than the email or token, and the login flow does not reveal whether an address is registered (the reason is only logged). Keep new log lines in that style.
- **Scrubber log line** contains only the cutoff timestamp.
- **Webhook data minimization.** Inbound Resend events persist only the `svix-id` and event type in `webhook_events`; email metadata is never stored.
- **Response caching.** HTML responses are `cache-control: no-store` (see [Security Hardening and Invariants](../concepts/security-hardening.md)), so PII pages are not retained by caches.

## Backups and copies

Scrubbing and deletion act on the live database only. On stage, DigitalOcean keeps daily backups of the managed PostgreSQL cluster for seven days, so scrubbed telemetry and deleted members remain recoverable from a restore point until it ages out. Nothing in the repository schedules backups. An operator's off-platform `pg_dump` contains member PII and must be kept outside the repository (`DEPLOY.md` § Backups and restore). Spaces objects are not backed up by DigitalOcean, so a purged upload is gone.

## Checklist for changes

- New member-visible query touching sightings: use or extend `list_for_asset_member_view/1`; never `select` raw telemetry columns for non-admins.
- New raw telemetry column on `sightings`: add it to `Sighting.scrub_changeset/1` and the SPEC §20 list, and decide whether it belongs in `@member_view_fields` (default no).
- New table with a member FK: choose `on_delete` deliberately and extend the delete-cascade test; if it stores object keys, extend `purge_uploads/1`.
- New directory field: add it to `@directory_fields`, review search exposure, and update the directory test.
- Retention window is `MC_EMCOMM_SIGHTING_RAW_RETENTION_DAYS` (integer days, default 90), read at runtime by `config/runtime.exs`.
