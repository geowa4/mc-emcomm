---
type: architecture concept
title: Data Model and Persistence
description: How McEmcomm models its data in PostgreSQL/PostGIS through Ecto schemas grouped by context, including geography columns, on_delete referential rules, fields that must never be cast, the migration history, and the expand-contract policy required because a deploy migrates before it restarts, so the old release runs against the new schema.
tags: [ecto, postgres, postgis, schema, migrations, referential-integrity, changesets, expand-contract]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-31T20:05:15.603Z
sources:
  - id: openwiki-source-3956cbdebbe68ffaa677bd08
    resource: repo://.claude/skills/stage-database/SKILL.md
  - id: openwiki-source-6cad4b8eed1eda2e4658d2d0
    resource: repo://.credo.exs
  - id: openwiki-source-0bab16f7cc3ad7df249549d6
    resource: repo://config/config.exs
  - id: openwiki-source-f317ee207e1653d2033c81a4
    resource: repo://CONTRIBUTING.md
  - id: openwiki-source-bea4f5de16089e6c6d9ac38e
    resource: repo://credo/cast_programmatic_field.ex
  - id: openwiki-source-e25c4cd9f03179288b97c35b
    resource: repo://credo/safe_migration.ex
  - id: openwiki-source-1a6effb048d19cdd34576d31
    resource: repo://DEPLOY.md
  - id: openwiki-source-2a2101abb0d68047b8e73cb5
    resource: repo://deploy/do/deploy.sh
  - id: openwiki-source-c1cbef47a80b279642e4308b
    resource: repo://deploy/do/provision.sh
  - id: openwiki-source-4f255826505d5fae0dd240c4
    resource: repo://lib/mc_emcomm/account_merge.ex
  - id: openwiki-source-2eace9aea7c1cbc13e165d8f
    resource: repo://lib/mc_emcomm/accounts.ex
  - id: openwiki-source-d4540d564faa5548676b6803
    resource: repo://lib/mc_emcomm/accounts/email_claim.ex
  - id: openwiki-source-fb5a211c908f2ebf90f34035
    resource: repo://lib/mc_emcomm/accounts/two_factor_throttle.ex
  - id: openwiki-source-4550d620752485f245caab64
    resource: repo://lib/mc_emcomm/accounts/user_token.ex
  - id: openwiki-source-416a374992ad94204d3db054
    resource: repo://lib/mc_emcomm/accounts/user.ex
  - id: openwiki-source-3bd17ce142c12f1739acb528
    resource: repo://lib/mc_emcomm/courses/member_course.ex
  - id: openwiki-source-416e4e1b5d6f34566438bd3e
    resource: repo://lib/mc_emcomm/members/member.ex
  - id: openwiki-source-f876933f57c8d63be4dc43b4
    resource: repo://lib/mc_emcomm/net.ex
  - id: openwiki-source-052ff78c3ce089c0be2e0a9b
    resource: repo://lib/mc_emcomm/net/net_checkin.ex
  - id: openwiki-source-f7e03958e519528a282273a2
    resource: repo://lib/mc_emcomm/net/net_session.ex
  - id: openwiki-source-b48491ba41ae1923e496adb5
    resource: repo://lib/mc_emcomm/oauth/client.ex
  - id: openwiki-source-44a1ee6ac714bb94da35c5b8
    resource: repo://lib/mc_emcomm/operations.ex
  - id: openwiki-source-8ab9c8129e04f88c2e501b3b
    resource: repo://lib/mc_emcomm/operations/operation_route.ex
  - id: openwiki-source-6f0e8027f7eef0f58bf04f82
    resource: repo://lib/mc_emcomm/operations/operation_rsvp.ex
  - id: openwiki-source-8d0e7f872e28b07c8d70994c
    resource: repo://lib/mc_emcomm/operations/operation_tactical_call_sign.ex
  - id: openwiki-source-6fc61b19d41881b9f75dd8c5
    resource: repo://lib/mc_emcomm/operations/operation.ex
  - id: openwiki-source-5e796e8ebe1b89cb6dfd1e41
    resource: repo://lib/mc_emcomm/postgrex_types.ex
  - id: openwiki-source-a21487de0348af808875a97c
    resource: repo://lib/mc_emcomm/release.ex
  - id: openwiki-source-6abfd0229d5a3f38ba317f10
    resource: repo://lib/mc_emcomm/repo.ex
  - id: openwiki-source-ed000add9b11fc12a00da059
    resource: repo://lib/mc_emcomm/sightings.ex
  - id: openwiki-source-9b18d8cf170ebb0edfb9d94f
    resource: repo://lib/mc_emcomm/sightings/sighting.ex
  - id: openwiki-source-e686eefac9f35141f04194ef
    resource: repo://lib/mc_emcomm/tactical_call_sign.ex
  - id: openwiki-source-576ccf87137431d982546b3e
    resource: repo://priv/repo/migrations/20260831000000_create_initial_schema.exs
  - id: openwiki-source-8a8eff638772f2eec5d657cf
    resource: repo://priv/repo/migrations/20261226190100_widen_operation_rsvp_note.exs
  - id: openwiki-source-d7d713f858e304405e83399d
    resource: repo://priv/repo/migrations/20261227003000_create_users_two_factor_throttles.exs
  - id: openwiki-source-0fed2856fef9ceb22f8b22b9
    resource: repo://priv/repo/migrations/20261229170000_create_frequencies_and_radio_plans.exs
  - id: openwiki-source-c193d40a6466211099cf8338
    resource: repo://SPEC.md
  - id: openwiki-source-8552b20f6d4a78456ea108f5
    resource: repo://test/mc_emcomm/member_foreign_keys_test.exs
  - id: openwiki-source-f067984a755eec8f8d1c18b2
    resource: repo://test/mc_emcomm/schema_contract_test.exs
generated: { by: "claude-code", at: "2026-12-31T20:05:15.603Z" }
---

# Data Model and Persistence

McEmcomm persists everything in a single PostgreSQL 18 database through `McEmcomm.Repo` (a plain `Ecto.Repo` on `Ecto.Adapters.Postgres`). The database must have the `citext` and `postgis` extensions; the baseline migration creates both, so plain Postgres cannot run the app. The schema itself is the migration and the Ecto schemas; `SPEC.md` §7 holds only the rules they cannot express. This page explains how the pieces fit and which rules a change must respect.

Related pages: [Storage and Uploads](storage-and-uploads.md) (object keys stored in these tables), [Geofencing and Sightings](../concepts/geofencing-and-sightings.md), [Membership and Accounts](../concepts/membership-and-accounts.md), [GPX Routes](../concepts/gpx-routes.md) (`operation_routes`), [Net Logger](../concepts/net-logger.md) (`net_checkins`), [Tactical Call Signs and Nearest Stations](../concepts/tactical-call-signs-and-nearest-stations.md), and the operational procedure in [Database Migrations](../workflows/database-migrations.md).

A note on `SPEC.md` references: its §7 is subdivided as §7.1–§7.34 (tables in §7.1–§7.22 and §7.25–§7.34, the referential-integrity summary in §7.23, the migration history in §7.24), and the cast-rule paragraph sits directly under the `## 7. Data model` heading. It no longer lists columns or indexes, and tables without a rule of their own have no subsection. Cite section numbers, which are stable; `test/project/docs_test.exs` fails on a citation that does not exist.

## Repo and type wiring

- `McEmcomm.Repo` is the only repo. `config/config.exs` sets `types: McEmcomm.PostgrexTypes` on it.
- `McEmcomm.PostgrexTypes` (`lib/mc_emcomm/postgrex_types.ex`) is defined with `Postgrex.Types.define/3` from `Geo.PostGIS.Extension` plus the standard Ecto Postgres extensions. This is what lets Postgrex encode and decode `geography` values as `%Geo.Point{}` structs.
- Schemas declare point fields as `Geo.PostGIS.Geometry` (for example `Member.qth_point`, `Sighting.point`) and `remote_ip` as `EctoNetwork.INET`.
- Enums (`members.status`, `members.license_class`, `operations.visibility`, `operation_attendance.source`, `operation_rsvps.response`, `oauth_tokens.kind`) are `Ecto.Enum` fields stored as plain `string` columns. The constraint lives only on the Elixir side, not as a Postgres enum type.
- All tables have a bigserial `id` and `utc_datetime` timestamps, except append-only tables (`users_tokens`, `users_recovery_codes`, the OAuth code/token tables, `webhook_events`) that carry only `inserted_at`, and `membership_audit`, which uses a `utc_datetime_usec` `inserted_at` defaulting to `now()`.

## Schemas by context

Each context module under `lib/mc_emcomm/` owns its schemas and is the only place that should write them.

| Context | Tables | Notes |
|---|---|---|
| `Accounts` | `users`, `users_tokens`, `users_recovery_codes`, `users_two_factor_throttles`, `users_emails` | `email` is `citext`. `users` holds the admin flag, TOTP columns, and merge markers. A throttle row counts wrong authenticator codes, one per account and login method (password or magic link); it is read and written only under the lock on its `users` row. |
| `Members` | `members`, `positions`, `member_positions`, `membership_audit` | Leadership is relational; there is no `members.role` column. |
| `Capabilities`, `Courses`, `Certifications` | `capabilities`/`member_capabilities`, `courses`/`member_courses`, `certifications`/`member_certifications` | Admin catalogs plus per-member join rows with a unique `(member_id, catalog_id)`. |
| `Assets` | `assets` | `public_id` is a unique `char(6)` Crockford code. |
| `Operations` | `operations`, `operation_locations`, `operation_attachments`, `operation_attendance`, `operation_rsvps`, `operation_routes`, `operation_tactical_call_signs`, `operation_radio_plans`, `operation_radio_plan_channels` | Operations own geofenced locations, GPX-derived routes (§7.30), a per-member tactical call sign plan (§7.31) and at most one ICS 205 radio plan (§7.33, §7.34). |
| `Frequencies` | `frequencies` | The ICS 217A list (§7.32); see [Frequencies and Radio Plans](../concepts/frequencies-and-radio-plans.md). |
| `Sightings` | `sightings` | One wide row populated in three update points, then scrubbed; `user_id` records the logged-in scanner. |
| `Net` | `net_sessions`, `net_checkins` | APRS keyword routing and idempotent check-ins; each check-in may carry a snapshot `tactical_call_sign`. |
| `Locations` | `default_locations` | Admin catalog of rally points. |
| `Content` | `documents` | Object-storage keys, not file bytes. |
| `Inbound` | `webhook_events` | Only `svix_id` and event type, never email content. |
| `OAuth` | `oauth_clients`, `oauth_authorization_codes`, `oauth_tokens` | Back the MCP connector's authorization server. |

Tables that reference object storage (`member_courses.evidence_*`, `member_certifications.task_book_*`/`certificate_*`, `assets.image_*`, `operation_attachments.key`, `documents.key`) store only the key, filename and content type; see [Storage and Uploads](storage-and-uploads.md).

### `net_checkins` columns

`McEmcomm.Net.NetCheckin` (`SPEC.md` §7.17) is a log row, and each stint on a net is its own row:

| Column | Notes |
|---|---|
| `call_sign` | `citext`, required; trimmed and upcased by the changeset. |
| `tactical_call_sign` | Nullable `citext`, at most 32 characters; `TacticalCallSign.validate/2` trims, collapses inner whitespace and stores blank as `nil`. It is the name the station goes by on this net; `NetCheckin.display_name/1` prefers it over `call_sign`. Unindexed on purpose, because it is only looked up within one net. |
| `aprs_call_sign` | Full APRS station id with SSID; non-null marks the station APRS-tracked. Never cast. |
| `member_id` | `nilify_all`; matched by call sign in the context. |
| `location_name`, `location_point` | Snapshot label and point. |
| `notes`, `recorded_at`, `ended_at` | Both timestamps are `utc_datetime_usec`; `ended_at` is null while the station is on the air. |
| `idempotency_key` | 1-128 characters, a client retry key for MCP check-ins. |

`NetCheckin.changeset/2` casts `tactical_call_sign` and `idempotency_key` along with the ids the context supplies. `update_changeset/2` (corrections after entry) casts only `call_sign`, `tactical_call_sign` and `notes`. Uniqueness of a tactical call sign among the stations on the air is not a database constraint: `Net` validates it in code against open check-ins whose call sign differs, while holding a lock on the net's row so two requests cannot both find the name free. `validate_tactical_call_sign_free/1` covers a new check-in; `validate_correction_keeps_name_unique/2` covers a correction, including one that only changes the call sign of a named check-in still on the air. The same operator may hold it on more than one open row.

### Tactical call sign plan and routes

- `operation_tactical_call_signs` (`OperationTacticalCallSign`, §7.31) stores the tactical call sign planned for a member on an operation. Both foreign keys are `delete_all`. Two unique indexes apply: `(operation_id, member_id)`, so a member has one per operation, and `(operation_id, tactical_call_sign)` named `operation_tactical_call_signs_sign_index`, so a name belongs to one member per operation, compared case-insensitively because the column is `citext`. Only `tactical_call_sign` is cast; `Operations.set_tactical_call_sign/3` sets the ids and upserts with `{:replace, [:tactical_call_sign, :updated_at]}` (a blank value deletes the row). The plan is copied onto check-ins when a station joins a net assigned to the operation (or when a net is assigned to an operation with stations already on the air), and changing the plan does not rename stations already on the air. Account merge moves these rows like RSVPs and attendance, and where both profiles have one for an operation the survivor's stands.
- `operation_routes` (`OperationRoute`, §7.30) holds one row per GPX `trk` or `rte`, with `name` (at most 255), `position` (preload order, then `id`), `path` and `length_m`. `attachment_id` is `delete_all`, so a route disappears with the file it was read from. `OperationRoute.changeset/1` takes no attrs at all: rows are built only by `Operations.import_gpx/1` and `copy_operation/3`, which re-points copied routes at the copied attachments.

### Entity relationships

```mermaid
erDiagram
    users ||--o| members : "has profile"
    users ||--o{ users_tokens : "owns"
    users ||--o{ users_emails : "extra addresses"
    users ||--o{ oauth_tokens : "granted"
    members ||--o{ member_positions : "holds"
    positions ||--o| member_positions : "single holder"
    members ||--o{ membership_audit : "status history"
    members ||--o{ member_courses : "records"
    courses ||--o{ member_courses : "catalog"
    members ||--o{ member_certifications : "records"
    certifications ||--o{ member_certifications : "catalog"
    operations ||--o{ operation_locations : "geofenced sites"
    operations ||--o{ operation_attendance : "who showed up"
    operations ||--o{ operation_rsvps : "intent"
    operations ||--o{ operation_attachments : "files"
    operation_attachments ||--o{ operation_routes : "GPX tracks"
    operations ||--o{ operation_routes : "map lines"
    operations ||--o{ operation_tactical_call_signs : "planned names"
    members ||--o{ operation_tactical_call_signs : "assigned"
    users ||--o{ sightings : "scanned by"
    members ||--o{ operation_attendance : "attends"
    members ||--o{ operation_rsvps : "replies"
    assets ||--o{ sightings : "QR scans"
    operation_locations ||--o{ sightings : "geofence match"
    net_sessions ||--o{ net_checkins : "stations"
    members ||--o{ net_sessions : "started by"
    operations ||--o{ net_sessions : "optional link"
```

Caption: main entities and their foreign-key relationships; leaf catalogs (`capabilities`, `documents`, `default_locations`, `webhook_events`) and the other OAuth tables are omitted.

## PostGIS geography usage

- Every point column is `geography(Point,4326)`: `members.qth_point`, `operation_locations.point` (NOT NULL), `sightings.point`, `net_checkins.location_point`, and `default_locations.point` (NOT NULL). `geography` means distances are in meters, with no projection handling in application code. The one non-point spatial column is `operation_routes.path`, a NOT NULL `geography(MultiLineString,4326)` (a GPX track's segments stay separate lines); it is read back for map drawing and has only plain btree indexes on `operation_id` and `attachment_id`.
- GiST indexes exist only where the column is searched spatially: `members.qth_point`, `operation_locations.point`, and `sightings.point`; `test/mc_emcomm/schema_contract_test.exs` checks it. `net_checkins.location_point`, `default_locations.point` and `operation_routes.path` are deliberately unindexed because they are never searched spatially.
- Geofence matching runs in the database. `Operations.match_location/2` joins `operation_locations` to `operations`, requires the timestamp to fall within the operation window, filters with `ST_DWithin(l.point, ^point, l.geofence_radius_m)`, orders by `ST_Distance`, and takes the nearest one (limit 1). `geofence_radius_m` defaults to 500. See [Geofencing and Sightings](../concepts/geofencing-and-sightings.md).
- Route geometry is also prepared in SQL. `Operations.import_gpx/1` replaces an attachment's routes in one transaction, then runs an `update_all` that sets `length_m` from `ST_Length(path)` on the line as uploaded and afterwards overwrites `path` with `ST_Simplify` output (Douglas-Peucker, about 5 m tolerance), so `length_m` reflects the uncompressed line. See [GPX Routes](../concepts/gpx-routes.md).
- `net_checkins.location_point` is a snapshot copy of a point (a member's QTH, an APRS report, a catalog or operation location), never a reference, so later edits to the source do not rewrite history (`SPEC.md` §7.17). `net_checkins.tactical_call_sign` is a snapshot in the same sense. `Net.aprs_filter_inputs/0` feeds net-location points and tracked station ids to the APRS filter.
- Web inputs become `%Geo.Point{coordinates: {lng, lat}, srid: 4326}` in `McEmcommWeb.MapHelpers`; note longitude comes first.

## Referential integrity

Foreign-key behaviour is chosen per relationship. `SPEC.md` §7.23 states the principle, and `test/mc_emcomm/schema_contract_test.exs` reads the rules from the database and compares them with its list, so a new `nilify_all` or `nothing` key fails until it is added there:

- **`delete_all`** for owned children: tokens, recovery codes and additional emails of a user; `members.user_id`; positions and catalog join rows; `membership_audit.member_id`; `operation_locations`, attachments, attendance, RSVPs, routes (by both `operation_id` and `attachment_id`) tactical call sign plan rows (both sides) and the radio plan of an operation; a radio plan's channels; `sightings.asset_id`; `net_checkins.net_session_id`; OAuth codes and tokens by `user_id`. Deleting a user therefore removes their member profile and everything under it.
- **`nilify_all`** where history should survive the referent: `sightings.{user_id, member_id, operation_id, operation_location_id}`, `operation_attendance.sighting_id`, `net_sessions.{net_control_member_id, operation_id}`, `net_checkins.member_id`, `certifications.prerequisite_course_id`, `operation_radio_plan_channels.frequency_id` (a channel is a copy, so deleting a frequency only forgets the link), and `users.merged_into_id`.
- **`nothing`** (the delete is blocked) where deletion would orphan authorship: `membership_audit.actor_user_id`, `operations.created_by_id`, `operation_attachments.uploaded_by_id`, and `net_sessions.started_by_member_id`.
- The application never deletes a `members` row (a member who leaves is set `inactive`), but the member foreign keys still define what a direct delete would do. `test/mc_emcomm/member_foreign_keys_test.exs` pins it: sightings and check-ins are de-linked, a check-in keeps its call sign text, net control is vacated, and a member who started a net cannot be deleted.
- OAuth `client_id` on codes and tokens is a plain string, not a foreign key, because the optional static client configured from the environment has no row.

Beyond foreign keys the database enforces invariants that application code relies on:

- `member_positions` has a unique index on `position_id` alone, so every leadership position is single-holder as a database fact; assigning a held position is a takeover in one transaction. A member may hold several positions.
- Check constraints: `positions.sort_order_positive`, `operations.ends_at_after_starts_at`, `operation_attachments.description_not_empty`.
- Unique partial indexes: `members.call_sign` (where not null), `net_sessions.aprs_keyword` where `ended_at IS NULL` (an APRS packet routes to exactly one active net, while ended nets may reuse keywords), and `net_checkins (net_session_id, idempotency_key)` where the key is not null (retry-safe MCP check-ins; `NetCheckin.changeset/2` maps the index `net_checkins_idempotency_key_index` to "was already used on this net"). The tactical call sign plan adds two ordinary unique indexes (see above).
- `operation_attendance`, `operation_rsvps` and `operation_tactical_call_signs` are unique on `(operation_id, member_id)`; writers use `on_conflict: :nothing` (attendance), `{:replace, [:response, :note, :responded_at, :updated_at]}` (RSVPs) and `{:replace, [:tactical_call_sign, :updated_at]}` (the plan) so repeated scans, replies and edits are idempotent.
- Email uniqueness spans two tables (`SPEC.md` §7.29). `users.email` and `users_emails.email` each have a unique index; `User.email_changeset/3` additionally rejects an address present in `users_emails` with "has already been taken". No index spans the two, so every write that stores an address also goes through `McEmcomm.Accounts.EmailClaim.claim_email/1`: inside the insert's or update's transaction it takes an advisory lock on the address and looks in the other table, so two racing requests cannot give one address to two accounts.

## Cast and mass-assignment rules

Changesets are role-specific: the schema exposes separate functions for self-service, admin and programmatic writes, and fields that confer privilege or are system-derived are never passed to `cast/3`. They are set with `Ecto.Changeset.change/2` from trusted context code. `SPEC.md` §7 states the rule and the Credo check `McEmcomm.Credo.CastProgrammaticField` (`MC0003`) enforces it for every `belongs_to` key and for the privilege and credential columns listed in `.credo.exs`.

Fields that must never appear in `cast/3`:

| Field | How it is written instead |
|---|---|
| `users.is_admin` | `User.admin_changeset/1` via `Accounts.promote_to_admin/1`, reached by `McEmcomm.Release.promote_admin/1` from the release. |
| `users.totp_secret`, `totp_confirmed_at`, `totp_last_used_at` and users recovery codes | Set only on confirmed enrollment or by `Accounts.disable_totp/1` (`Release.disable_totp/1`). `totp_secret` and `hashed_password` are `redact: true`. |
| `users.deactivated_at`, `users.merged_into_id` | `User.deactivate_changeset/2` during account merge; it also clears the password and admin flag and swaps the email for a placeholder under `.invalid`. |
| `members.user_id`, `members.status` on an invitation | Set on the struct; `invitation_changeset/2` casts only `name` and `call_sign`. |
| `members.status` | `Member.status_changeset/2`, driven by the transition flow that also writes `membership_audit` in the same transaction, under a lock on the member's row. Invitations set `user_id` and `status` on the struct, never cast. |
| `operation_radio_plans.operation_id`, channel `position` and the copied frequency details | Set by the context; `RadioPlanChannel.changeset/2` casts only `zone_group`, `channel_number`, `function`, `assignment` and `remarks`. |
| `net_sessions.net_control_member_id` | `NetSession.net_control_changeset/2` uses `change/2`; "the id is never cast from user input". |
| `net_checkins.aprs_call_sign` and the location snapshot on update | `NetCheckin.aprs_position_changeset/3` uses `change/2` to set `aprs_call_sign`, `location_name: "APRS"` and the point. `update_changeset/2` casts only `call_sign`, `tactical_call_sign` and `notes`; `member_id` is re-matched and the snapshot resolved in the context. |
| `sightings.verified` | No application code writes it; it is shown, and stays at its default `false`. The submitter's `submit/3` allow-lists `note` and `claimed_responsibility`; `member_id` is resolved server-side, and `operation_id` and `operation_location_id` are set only by `Sighting.match_changeset/3`, which uses `change/2`. |
| `sightings.user_id` | `visit_changeset/2` does not cast it; `Sightings.record_visit/2` sets it from the logged-in user. It is `nil` only for rows that predate the login requirement or whose account was later deleted (`nilify_all`). |
| `operation_routes` (every field) | `OperationRoute.changeset/1` casts nothing; only `Operations.import_gpx/1` and `copy_operation/3` build rows. |
| `operation_tactical_call_signs.operation_id`, `member_id` | The context sets them; `OperationTacticalCallSign.changeset/2` casts only `tactical_call_sign`. |
| `member_courses.verified`, `member_certifications.verified` | No changeset casts them and no application code writes them, so they stay at the default `false`. An admin verification feature is listed as future work (`SPEC.md` §22). |
| `oauth_clients.client_id`, `hashed_secret` | Set by `OAuth.Clients.register/1`; `Client.registration_changeset/2` casts only RFC 7591 metadata. |
| Every column of `oauth_authorization_codes` and `oauth_tokens` | Written only by the OAuth modules; stored as SHA-256 digests (`hashed_code`, `hashed_token`) and returned raw once. |
| `operation_rsvps.operation_id`, `member_id`, `responded_at` | Set by `Operations.rsvp/3`; only `response` and `note` are cast. |
| `users_emails.user_id` | Set by the context after a verified add-email token. |

Two clarifications keep this honest. First, the spec's general rule is "every `*_id` a context resolves itself": user-facing changesets (the profile form, the sighting submit form, the net form) take no ownership ids from params. The older schemas that still cast ids are listed under `grandfathered` in `.credo.exs`, and `SPEC.md` §7 requires their contexts to overwrite or allow-list caller input first (for example `Net.check_in/2` overwrites `net_session_id`, `member_id`, `recorded_at` and the location snapshot); a new schema that casts such an id fails `mix credo`. A few internal changesets do cast ids (for example `MemberCourse.member_changeset/2`, `NetCheckin.changeset/2` with `net_session_id` and `member_id`, `NetSession.changeset/2` with `started_by_member_id`, `Operation.changeset/2` with `created_by_id`) because the calling context builds those attrs from trusted state, so when exposing a new form do not forward raw params into them. Second, normalization lives in changesets: call signs are trimmed and upcased, blank emergency-contact values become `nil`, and a partial emergency contact requires name and phone.

When adding a column, decide first whether any user can influence it. If it grants privilege, records a verification, or links ownership, write a dedicated `change/2`-based function and add a test that params cannot set it.

## Migration history

`priv/repo/migrations/` starts from one baseline migration, `20260831000000_create_initial_schema`. The app was not live when the whole pre-launch history was collapsed into it (last squashed on 2026-12-20, per the migration header), so the baseline enables `citext` and `postgis` and creates every table in its final shape, with every index built inside the transaction because the tables start empty. Its header also records two design facts: positions are relational and single-holder, and secrets (TOTP recovery codes, OAuth client secrets, authorization codes and tokens) are stored only as SHA-256 digests.

Three migrations follow the baseline so far:

- `20261226190100_widen_operation_rsvp_note` turns `operation_rsvps.note` from `varchar(255)` into `text`, because the changeset allows 500 characters. The limit is enforced only by the changeset, which counts graphemes while PostgreSQL counts code points.
- `20261227003000_create_users_two_factor_throttles` creates `users_two_factor_throttles` with a `delete_all` key to `users` and a unique index on `(user_id, primary_factor)`, under a 5-second `lock_timeout`. The table is new and the old release never touches it, so the index is built inside the transaction and no later contracting migration is needed.
- `20261229170000_create_frequencies_and_radio_plans` creates `frequencies`, `operation_radio_plans` (unique on `operation_id`) and `operation_radio_plan_channels` (unique on `(radio_plan_id, frequency_id)`), also new tables that the old release never touches. Frequencies are `decimal(12,4)` MHz.

Databases created before the collapse are not upgraded in place; they are recreated. In development that is `mix podman.down`, `mix podman.up`, `mix ecto.setup`; on stage it is the "Start the database over" procedure of the `stage-database` skill (`.claude/skills/stage-database/SKILL.md`; see [Agent Skills](../workflows/agent-skills.md)). That procedure stops `app`, deletes and recreates the `mc_emcomm_stage` database (which deletes all stage data, including the administrator account), re-enables `citext` and `postgis` and restores the app user's ownership as `doadmin`, then migrates the baseline and creates the first administrator again. The same skill restores a DigitalOcean backup into a new cluster, which is a separate path and does not touch the migration history. `SPEC.md` §7.24 records the collapse and requires every later change to follow the expand-contract rules below.

## Expand-contract policy

A deploy migrates the database before it restarts the app, so the old release runs against the new schema until the restart (`CONTRIBUTING.md` § Database & migrations). On the DigitalOcean stage droplet, `deploy/do/deploy.sh` builds the new release, runs the migrator while the previous release is still serving, and only then restarts `app.service`, so the old code always meets the new schema. If the build or migration fails the script exits before the restart and the old release keeps running; a failed migration, though, comes after `mix release --overwrite`, so the release on disk is already the new code until the cause is fixed. The Credo check `McEmcomm.Credo.SafeMigration` (`MC0004`) refuses most migrations newer than the baseline that break rules 1 to 3. The rules are:

1. **Never contract in the deploy that stops using something.** An additive migration may ship together with the code that uses it, because the old release ignores the addition. A contracting migration (drop, rename, `NOT NULL`) ships in a later deploy, once no old code runs.
2. **Indexes on live tables are built concurrently**, with `@disable_ddl_transaction true` and `@disable_migration_lock true`. Indexes on brand-new tables may be built inside the transaction because nothing reads them yet.
3. **CHECK constraints are added `NOT VALID`** and validated by `VALIDATE CONSTRAINT` in a later migration.
4. **Set `lock_timeout` / `statement_timeout`** for DDL that might be slow. Adding a nullable column with no default is catalog-only and needs none.
5. The default Ecto `migration_lock` (`:table_lock`) is kept; `:pg_advisory_lock` is opt-in through `config :mc_emcomm, McEmcomm.Repo, migration_lock: :pg_advisory_lock`.
6. **New columns must be safe for old code.** Old code must ignore new nullable columns and tables, and a new flag must not be the only thing that enforces a rule the old release still has to respect.

### How migrations run

In production `McEmcomm.Release.migrate/0` loads the app, starts `:ssl`, and for each configured repo calls `Ecto.Migrator.run(repo, :up, all: true)` inside `Ecto.Migrator.with_repo/2`. It is wrapped by `rel/overlays/bin/migrate`, which `deploy/do/deploy.sh` calls after building the release and before restarting `app.service`. The stage database is a DigitalOcean managed PostgreSQL 18 cluster; because the application user is not a superuser there, `deploy/do/provision.sh` enables the `citext` and `postgis` extensions as the cluster admin, so the baseline migration finds them already present. Never run `mix ecto.migrate` on a production box. `Release.rollback/2` exists for emergencies, but a rollback of an expand step is only safe if the running code does not use it. The same module hosts operator commands: `promote_admin/1` and `disable_totp/1`, which touch fields excluded from `cast/3`, and `revoke_connector_tokens/1`. The `stage-accounts` skill runs them on the stage host with `rpc` against the live node; `eval` also works for them when the app is down, because it starts no Repo and each wraps its work in `with_repo`.

In development, `mix setup` / `mix ecto.setup` creates, migrates and seeds. `priv/repo/seeds.exs` is idempotent and creates an admin, members, catalogs, operations and assets; it is the only source of the nine-seat positions catalog, because production ships `positions` empty and admins manage it at `/admin/positions`. Tests use the Ecto SQL Sandbox against the same PostGIS-enabled PostgreSQL 18 (local `postgis/postgis:18-3.7-alpine` under podman; CI uses a `postgis/postgis:18-3.7` service container).

## Retention and privacy at the data layer

The raw session token (`users_tokens.token`) and `sightings.session_token` are `redact: true`, as is every hashed credential, so none appears in `inspect` output or logs; the schema contract test checks every such field.

`sightings` is the one table with raw telemetry (IP, user agent, client hints, geolocation), alongside the `user_id` of the account that made the scan. `McEmcomm.RetentionScrubber` periodically applies `Sighting.scrub_changeset/1`, nulling those columns and stamping `scrubbed_at`; the horizon is `MC_EMCOMM_SIGHTING_RAW_RETENTION_DAYS` (default 90). `sightings` has no call sign column: who submitted comes from the linked member and account. Member-facing queries select only the submission columns of rows with a non-null `submitted_at`, plus the linked member's call sign and email while that member is approved; admin views return whole rows. `webhook_events` stores only the delivery id and event type.

## Safe-change checklist

- New table or nullable column: additive migration, no contract step needed; add indexes on live tables concurrently outside a transaction.
- Restricting or dropping something: split across two deployments.
- New point column: use `geography(Point,4326)`, the `Geo.PostGIS.Geometry` field type, and a GiST index only if it will be searched with `ST_DWithin` or `ST_Distance`.
- New foreign key: pick `delete_all`, `nilify_all` or `nothing` deliberately; anything other than `delete_all` goes in the list in `test/mc_emcomm/schema_contract_test.exs`.
- New privileged or system-derived field: keep it out of `cast/3`.
- Update `SPEC.md` §7 only if a rule changed; it does not repeat columns, indexes, or constraints.
