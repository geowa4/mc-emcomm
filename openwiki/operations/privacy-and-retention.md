---
type: operations
title: Privacy and Retention
description: How member PII and sighting telemetry (recorded against the authenticated user_id, with raw unparsed user agent) are partitioned between public, member and admin audiences, how the hourly RetentionScrubber nulls raw sighting telemetry after 90 days, why member records are deactivated rather than deleted, how the member directory restricts columns, and which logging redaction rules apply.
tags: [privacy, retention, sightings, member-deletion, directory, logging, redaction, operations]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-31T20:05:15.603Z
sources:
  - id: openwiki-source-3956cbdebbe68ffaa677bd08
    resource: repo://.claude/skills/stage-database/SKILL.md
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
  - id: openwiki-source-4550d620752485f245caab64
    resource: repo://lib/mc_emcomm/accounts/user_token.ex
  - id: openwiki-source-416a374992ad94204d3db054
    resource: repo://lib/mc_emcomm/accounts/user.ex
  - id: openwiki-source-8db048b7a0a03f19039a1932
    resource: repo://lib/mc_emcomm/application.ex
  - id: openwiki-source-dc6ffb9a29278302503f1e9e
    resource: repo://lib/mc_emcomm/callsigns.ex
  - id: openwiki-source-c296ba4ab60abd0a31a037ca
    resource: repo://lib/mc_emcomm/callsigns/http.ex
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
  - id: openwiki-source-c193d40a6466211099cf8338
    resource: repo://SPEC.md
  - id: openwiki-source-8552b20f6d4a78456ea108f5
    resource: repo://test/mc_emcomm/member_foreign_keys_test.exs
  - id: openwiki-source-20f7d70514d3a175873cd714
    resource: repo://test/mc_emcomm/members/directory_test.exs
  - id: openwiki-source-e4ed56ee732f6bf5a283213c
    resource: repo://test/mc_emcomm/retention_scrubber_test.exs
  - id: openwiki-source-f067984a755eec8f8d1c18b2
    resource: repo://test/mc_emcomm/schema_contract_test.exs
  - id: openwiki-source-7bbc4f28fcea57caa3163138
    resource: repo://test/mc_emcomm/sightings_test.exs
generated: { by: "claude-code", at: "2026-12-31T20:05:15.603Z" }
---

# Privacy and Retention

This page is the operator and contributor view of what data each audience can see and how long raw data lives. The rules originate in SPEC.md §20 and §34 and the "Privacy & retention" section of `CONTRIBUTING.md`. They are enforced mainly in the data layer (`McEmcomm.Sightings`, `McEmcomm.Members`) rather than only in templates, so a new UI or MCP tool that reuses those query functions inherits the protection.

Related pages: [Geofencing and Sightings](../concepts/geofencing-and-sightings.md) (how sightings are recorded), [Membership and Accounts](../concepts/membership-and-accounts.md), [Permissions and Tiers](../concepts/permissions-and-tiers.md), [Security Hardening and Invariants](../concepts/security-hardening.md), and [Data Model and Persistence](../architecture/data-model-and-persistence.md).

## Audience matrix

| Data | Public routes | Approved members | Admins |
|---|---|---|---|
| Name and call sign of approved leadership position holders | Yes (About page) | Yes | Yes |
| Any other member PII (call signs, addresses, QTH points) | Never | Only the directory subset below | Yes |
| Directory subset: name, call sign, primary email, license class, positions, home location (QTH point) | No | Yes | Yes |
| Street address, additional email addresses, training records, membership status history | No | Own only | Yes |
| Emergency contacts | No | Own only | Yes |
| Sighting submission fields (note, claimed responsibility, verified, operation link) | No | Yes | Yes |
| Email and call sign of a sighting's submitter | No | Only while the submitter is an approved member | Yes |
| Sighting identity/visit (including the account that made the scan), client-environment and geolocation columns | No | No | Yes |

The rule that member PII never renders on public routes is a hard invariant (SPEC.md §20). Everything above the directory subset stays with the member and administrators.

## Sighting telemetry: query-layer gating

A sighting is built up across three update points (HTTP visit, socket connect/geolocation, form submit). The visit and geolocation steps capture `remote_ip`, `user_agent`, the `sec_ch_ua*` client hints, `accept_language`, `referer`, and the geolocation group (`point`, `accuracy`, `altitude`, `heading`, `speed`). Those are admin-only.

**Who made the sighting.** The sighting page is behind login, so `Sightings.record_visit/2` takes the authenticated `%User{}` and sets `sightings.user_id` itself; `Sighting.visit_changeset/2` does not cast `user_id`, so a request cannot choose it. An anonymous scan is redirected to log in and records nothing. The `user_id` foreign key is `on_delete: :nilify_all` (baseline migration `20260831000000_create_initial_schema`), so the column is null only for rows that predate the login requirement or whose account was later deleted. It is identity data: it appears in the admin view (`preload([:user, member: :user])`) and is not in the member projection.

**No user-agent parsing.** `user_agent` and the `sec_ch_ua*` hints are stored raw and never parsed. The schema has no derived browser/OS/device columns (the baseline creates none), and the `ua_inspector` dependency and crawler detection were removed (SPEC.md §7.11, §9.1). There is nothing derived from the user agent to scrub or to keep, so retention only has to null the raw columns. The sighting form asks for no call sign or other identity; `member_id` comes from the logged-in account's own profile.

`McEmcomm.Sightings` exposes two projections:

- `list_for_asset_member_view/1` selects an explicit allow-list (`@member_view_fields`: id, asset, submitted_at, member link, claimed responsibility, note, verified, operation/location links, timestamps) and only rows with a non-null `submitted_at`. It adds the submitter's `email` and `call_sign`, joined from the linked member as it is now and nil unless that member is approved. The raw columns are never selected, so they never leave the database for a member.
- `list_for_asset_admin_view/1` returns whole rows with the visiting account and linked member, so the admin log and map name the submitter whatever their status.

Callers choose the projection by role: `McEmcommWeb.InventoryLive.Show` picks the admin view only when `Scope.admin?/1` is true (and builds map markers only for admins), and the MCP `get_asset` tool uses the member view for everyone, admins included. When adding another consumer of sightings, use the member projection unless the audience is administrators; filtering in the template alone is not the contract.

## Retention scrub

```mermaid
flowchart TD
    A["RetentionScrubber init: schedule :scrub"] --> B["handle_info :scrub"]
    B --> C["read :sighting_raw_retention_days"]
    C --> D["cutoff = now minus N days"]
    D --> E["Sightings.scrub_before(cutoff)"]
    E --> F["rows with visited_at before cutoff and scrubbed_at null"]
    F --> G["Sighting.scrub_changeset: null raw columns, set scrubbed_at"]
    B --> I["AuthorizationCodes.purge_expired and Tokens.purge_expired"]
    B --> H["reschedule after interval"]
```

Caption: one hourly cycle of `McEmcomm.RetentionScrubber`. Its three tasks run in turn, each on its own.

**Mechanism.** `McEmcomm.RetentionScrubber` is a supervised GenServer that arms `Process.send_after(self(), :scrub, interval)` in `init/1` and re-arms it after every run. The default interval is one hour (`@interval_ms`), overridable through the `:interval_ms` start option. It is deliberately not Oban or any job framework (SPEC non-goal); periodic work in this app is a GenServer on a timer.

Each run executes three tasks in order: the sighting scrub, `OAuth.AuthorizationCodes.purge_expired/0` and `OAuth.Tokens.purge_expired/0`. The purges delete connector codes and tokens that expired more than a day ago. A task that raises, exits or throws is caught and logged as `Retention task <name> failed`, and neither the other tasks nor the next run are affected. The `:tasks` start option replaces the list in tests.

**Policy.** The sighting task reads `:sighting_raw_retention_days` via `Application.fetch_env!`, fed by `MC_EMCOMM_SIGHTING_RAW_RETENTION_DAYS` in `config/runtime.exs` (default `90`), computes a UTC cutoff, logs `Scrubbing sighting telemetry visited before <ISO8601 cutoff>`, and calls `Sightings.scrub_before/1`.

**What gets scrubbed.** `scrub_before/1` loads sightings with `visited_at < cutoff` and `scrubbed_at` null, and applies `Sighting.scrub_changeset/1` to each row individually. The changeset nulls `remote_ip`, `user_agent`, `sec_ch_ua`, `sec_ch_ua_platform`, `sec_ch_ua_mobile`, `accept_language`, `referer`, `point`, `accuracy`, `altitude`, `heading`, `speed`, and stamps `scrubbed_at`. It intentionally keeps:

- `user_id` (the account that made the scan; the sighting page requires login), and `session_token`,
- the client environment (timezone, screen, languages, connection type, touch),
- `geo_denied` and all timestamps (`visited_at`, `connected_at`, `located_at`),
- the whole submission group (note, claimed responsibility, verified, member/operation links).

Because the filter requires `scrubbed_at` to be null, the scrub is idempotent: scrubbed rows are not revisited. Note that the cutoff is based on `visited_at`, not `submitted_at`, so a submission made late still has its raw telemetry removed on the visit-time schedule. The scrub runs row by row and ignores individual update results, so a failing row does not stop the others or crash the process.

**Operational notes.**
- `McEmcomm.Application` starts the scrubber only when `:start_retention_scrubber` is not false. Test config disables it so a timer-driven scrub from an unowned process cannot race the SQL sandbox; tests call `Sightings.scrub_before/1` directly or start their own instance and `Ecto.Adapters.SQL.Sandbox.allow/3` it.
- Lowering the retention-days value applies retroactively on the next hourly tick; raising it cannot restore already-scrubbed data.
- The timer lives inside the app process, so the release must run continuously; on stage systemd keeps `app.service` up.
- Expired OAuth authorization codes and tokens are deleted by the same timer; see [OAuth Authorization Server](../integrations/oauth-authorization-server.md#operations-notes).

**Tests.** `test/mc_emcomm/sightings_test.exs` ("scrub_before/1 — retention") checks that an old sighting loses `remote_ip`, `user_agent` and `point`, gets `scrubbed_at`, keeps its `note`, and that a recent sighting is untouched. `test/mc_emcomm/retention_scrubber_test.exs` starts its own scrubber and checks that a run deletes expired codes and tokens and keeps the rest, that a task which raises, exits or throws stops neither the others nor the next run, and that the default list holds all three tasks.

## Members are deactivated, never deleted

The application never deletes a member record (SPEC.md §20). A member who leaves goes from `approved` to `inactive`, which keeps the profile, its records and its uploaded files and can be reversed. While they are inactive, their email and call sign no longer show on sightings outside the admin log. Account merge is the one path that erases personal details, from the retired profile.

Uploaded training files are still deleted from the bucket when no record references them any longer: when a file is replaced, a record is removed, or a course or certification is deleted (`Storage.delete_unreferenced/3`).

The foreign keys still say what would happen if a `members` row were deleted directly in the database (baseline migration `20260831000000_create_initial_schema.exs`):

- `delete_all`: `membership_audit` rows about the member, `member_positions`, capability, course and certification records, `operation_attendance`, `operation_rsvps` and planned `operation_tactical_call_signs`.
- `nilify_all`: `sightings.member_id`, `net_checkins.member_id` (the `call_sign` and `tactical_call_sign` text remain) and `net_sessions.net_control_member_id`.
- `nothing`: `net_sessions.started_by_member_id`, so the database refuses to delete a member who started a net.

Such a delete would not purge the member's files from the bucket. `test/mc_emcomm/member_foreign_keys_test.exs` covers the de-linking, the vacated net control and the refusal.

## Directory column restrictions

The approved-member directory (SPEC §30; web and MCP `search_members`) is built so that nothing beyond the directory fields can reach the page, by selecting columns in the query instead of trimming later (`McEmcomm.Members.list_directory/1`):

- Rows are `struct(m, @directory_fields)` with fields `id, user_id, name, call_sign, license_class, qth_point, status`. Street address (`qth_address`), emergency contact fields and the like arrive as `nil`.
- The preloaded `user` is `struct(u, [:id, :email])`, so `hashed_password` and `totp_secret` arrive as `nil` and `is_admin` is left at its schema default of `false` rather than the stored value.
- Positions are preloaded in sort order.
- Only the `:approved` status is listed by default. Other statuses (`:pending`, `:rejected`, `:inactive`) are available through `:status` for admin tools, and the docs say the caller must have checked admin rights; the function does not authorize.
- Search matches the name, call sign and **primary** email only, case-insensitively, trimmed and truncated to 100 characters, with `%`, `_` and `\` escaped so wildcards are literal. Additional email addresses (§29) are not searched, because a match would reveal one.
- `list_directory_locations/1` serves the directory map for approved members who have a QTH point and returns just `id, name, call_sign, qth_point`.
- Paging clamps out-of-range pages to the last page (default 25 per page); unknown sort or direction values fall back to name ascending.

[`test/mc_emcomm/members/directory_test.exs`](../../test/mc_emcomm/members/directory_test.exs#L17-L108) pins these behaviors: approved-only default, `qth_address` and emergency contact fields nil, no password hash or TOTP secret (and a default `is_admin`) on the user, a hidden alias email not being searchable (including through `list_directory_locations/1`), and wildcard literalness. The same file also covers sorting, paging and the located-members list (approved members with a QTH point only).

The LiveView test [`test/mc_emcomm_web/live/app_live/directory_test.exs`](../../test/mc_emcomm_web/live/app_live/directory_test.exs#L91-L106) checks the rendered side: the directory redirects anonymous visitors, users without a member profile and pending members, lists approved members only, and never renders a member's address or emergency contact (name or phone) on the page.

## Logging and redaction rules

- **Ecto redaction.** Secret-bearing schema fields are `redact: true` so they print as `**redacted**` in inspect output and logs: `users.password`, `current_password`, `hashed_password`, `totp_secret`, recovery codes' `hashed_code`, OAuth `hashed_code`, `hashed_secret` and `hashed_token`, the raw session token in `users_tokens.token`, and `sightings.session_token`. `test/mc_emcomm/schema_contract_test.exs` fails for a new credential or token column without `redact: true`.
- **Stored hashed.** OAuth tokens, codes and client secrets, and recovery codes are persisted as SHA-256 digests; raw values are returned once. Per `CONTRIBUTING.md`, tokens never appear in logs.
- **JSON logs with correlation only.** `config/runtime.exs` configures `LoggerJSON.Formatters.Basic` with metadata `[:request_id, :trace_id, :span_id]`; `McEmcommWeb.Plugs.TraceContext` copies the OpenTelemetry ids into `Logger.metadata`. Other request data is not attached to log lines by default, and there is no separate parameter-filtering configuration in the repo, so avoid putting PII or secrets into log messages or metadata.
- **Identify by id, not address.** Delivery-failure logs in the login, registration and settings LiveViews reference `user #{user.id}` and the error reason rather than the email or token, and the login flow does not reveal whether an address is registered (the reason is only logged). Keep new log lines in that style.
- **Scrubber log line** contains only the cutoff timestamp.
- **Webhook data minimization.** Inbound Resend events persist only the `svix-id` and event type in `webhook_events`; email metadata is never stored.
- **Response caching.** HTML responses are `cache-control: no-store` (see [Security Hardening and Invariants](../concepts/security-hardening.md)), so PII pages are not retained by caches.

## What leaves for third parties

A call sign that is looked up is sent to callook.info or HamDB, and nothing else about a person is (SPEC.md §20, §34). A guest's address and coordinates from a license record are never shown, stored or logged: `Callsigns.identify/1` drops both before anything is kept, and its cache is in memory only. License sync, for an approved member by themselves or by an administrator, shows the record's address and estimated location, and saves only the values the person chooses; a pending member cannot be synced. See [Call-Sign License Lookup](../integrations/call-sign-lookup.md).

## Backups and copies

Scrubbing and deletion act on the live database only. On stage, DigitalOcean keeps daily backups of the managed PostgreSQL cluster for seven days, so scrubbed telemetry remains recoverable from a restore point until it ages out. Nothing in the repository schedules backups. An off-platform dump, made with the `stage-database` skill's `dump.sh`, contains all of the members' data: it must stay outside the repository, and the user decides where it is kept and when it is deleted. A cluster restored from a backup is a second full copy until it is deleted. Spaces objects are not backed up by DigitalOcean, so a purged upload is gone.

## Checklist for changes

- New member-visible query touching sightings: use or extend `list_for_asset_member_view/1`; never `select` raw telemetry columns for non-admins.
- New raw telemetry column on `sightings`: add it to `Sighting.scrub_changeset/1` and the SPEC §20 list, and decide whether it belongs in `@member_view_fields` (default no).
- New table with a member FK: choose `on_delete` deliberately and extend `member_foreign_keys_test.exs` when history must survive; if it stores object keys, delete superseded objects through `Storage.delete_unreferenced/3`.
- New directory field: add it to `@directory_fields`, review search exposure, and update the directory test.
- Retention window is `MC_EMCOMM_SIGHTING_RAW_RETENTION_DAYS` (integer days, default 90), read at runtime by `config/runtime.exs`.
