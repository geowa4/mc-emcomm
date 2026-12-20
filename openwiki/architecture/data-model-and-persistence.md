---
type: architecture concept
title: Data Model and Persistence
description: How McEmcomm models its data in PostgreSQL/PostGIS through Ecto schemas grouped by context, including geography columns, on_delete referential rules, fields that must never be cast, the migration history, and the expand-contract policy required because old and new code share one database during a deploy.
tags: [ecto, postgres, postgis, schema, migrations, referential-integrity, changesets, expand-contract]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-20T23:50:05.766Z
sources:
  - id: openwiki-source-0bab16f7cc3ad7df249549d6
    resource: repo://config/config.exs
  - id: openwiki-source-f317ee207e1653d2033c81a4
    resource: repo://CONTRIBUTING.md
  - id: openwiki-source-1a6effb048d19cdd34576d31
    resource: repo://DEPLOY.md
  - id: openwiki-source-2a2101abb0d68047b8e73cb5
    resource: repo://deploy/do/deploy.sh
  - id: openwiki-source-c1cbef47a80b279642e4308b
    resource: repo://deploy/do/provision.sh
  - id: openwiki-source-4f255826505d5fae0dd240c4
    resource: repo://lib/mc_emcomm/account_merge.ex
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
  - id: openwiki-source-9b18d8cf170ebb0edfb9d94f
    resource: repo://lib/mc_emcomm/sightings/sighting.ex
  - id: openwiki-source-e686eefac9f35141f04194ef
    resource: repo://lib/mc_emcomm/tactical_call_sign.ex
  - id: openwiki-source-576ccf87137431d982546b3e
    resource: repo://priv/repo/migrations/20260831000000_create_initial_schema.exs
  - id: openwiki-source-fa9db0a5d1888e15bf42aec5
    resource: repo://priv/repo/migrations/20260903111135_add_totp_to_users.exs
  - id: openwiki-source-8ae365a1feeb69556f2a928d
    resource: repo://priv/repo/migrations/20260905204308_create_oauth_tables.exs
  - id: openwiki-source-1e61685f7cfad244d2114086
    resource: repo://priv/repo/migrations/20260905204309_add_idempotency_key_to_net_checkins.exs
  - id: openwiki-source-e8e7bc06b6ca32c016c55dcc
    resource: repo://priv/repo/migrations/20261129210509_record_user_on_sightings.exs
  - id: openwiki-source-94347462eb46624773a2b695
    resource: repo://priv/repo/migrations/20261129210510_index_sightings_user_id.exs
  - id: openwiki-source-0cb3efff4e22cce0eeb04a69
    resource: repo://priv/repo/migrations/20261130000030_create_operation_routes.exs
  - id: openwiki-source-e6927223de2c28ec0bfbe2c9
    resource: repo://priv/repo/migrations/20261130052333_add_tactical_call_signs.exs
  - id: openwiki-source-c193d40a6466211099cf8338
    resource: repo://SPEC.md
generated: { by: "claude-code", at: "2026-12-20T23:50:05.766Z" }
---

# Data Model and Persistence

McEmcomm persists everything in a single PostgreSQL 17 database through `McEmcomm.Repo` (a plain `Ecto.Repo` on `Ecto.Adapters.Postgres`). The database must have the `citext` and `postgis` extensions; the baseline migration creates both, so plain Postgres cannot run the app. `SPEC.md` §7 is the normative data-model specification; this page explains how the pieces fit and which rules a change must respect.

Related pages: [Storage and Uploads](storage-and-uploads.md) (object keys stored in these tables), [Geofencing and Sightings](../concepts/geofencing-and-sightings.md), [Membership and Accounts](../concepts/membership-and-accounts.md), [GPX Routes](../concepts/gpx-routes.md) (`operation_routes`), [Net Logger](../concepts/net-logger.md) (`net_checkins`), [Tactical Call Signs and Nearest Stations](../concepts/tactical-call-signs-and-nearest-stations.md), and the operational procedure in [Database Migrations](../workflows/database-migrations.md).

A note on `SPEC.md` references: its §7 is subdivided as §7.1–§7.31 (tables in §7.1–§7.22 and §7.25–§7.31, the referential-integrity summary in §7.23, the migration history in §7.24), and the cast-rule paragraph sits directly under the `## 7. Data model` heading. Cite these section numbers rather than line numbers, because the file grows as features are added.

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
| `Accounts` | `users`, `users_tokens`, `users_recovery_codes`, `users_emails` | `email` is `citext`. `users` holds the admin flag, TOTP columns, and merge markers. |
| `Members` | `members`, `positions`, `member_positions`, `membership_audit` | Leadership is relational; there is no `members.role` column. |
| `Capabilities`, `Courses`, `Certifications` | `capabilities`/`member_capabilities`, `courses`/`member_courses`, `certifications`/`member_certifications` | Admin catalogs plus per-member join rows with a unique `(member_id, catalog_id)`. |
| `Assets` | `assets` | `public_id` is a unique `char(6)` Crockford code. |
| `Operations` | `operations`, `operation_locations`, `operation_attachments`, `operation_attendance`, `operation_rsvps`, `operation_routes`, `operation_tactical_call_signs` | Operations own geofenced locations, GPX-derived routes (§7.30) and a per-member tactical call sign plan (§7.31). |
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

`NetCheckin.changeset/2` casts `tactical_call_sign` and `idempotency_key` along with the ids the context supplies. `update_changeset/2` (corrections after entry) casts only `call_sign`, `tactical_call_sign` and `notes`. Uniqueness of a tactical call sign among the stations on the air is not a database constraint: `Net` validates it in code (`validate_tactical_call_sign_free/1`) against open check-ins whose call sign differs, so the same operator may hold it on more than one open row.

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
- GiST indexes exist only where the column is searched spatially: `members.qth_point`, `operation_locations.point`, and `sightings.point` (`SPEC.md` §7 intro). `net_checkins.location_point`, `default_locations.point` and `operation_routes.path` are deliberately unindexed because they are never searched spatially.
- Geofence matching runs in the database. `Operations.match_location/2` joins `operation_locations` to `operations`, requires the timestamp to fall within the operation window, filters with `ST_DWithin(l.point, ^point, l.geofence_radius_m)`, orders by `ST_Distance`, and takes the nearest one (limit 1). `geofence_radius_m` defaults to 500. See [Geofencing and Sightings](../concepts/geofencing-and-sightings.md).
- Route geometry is also prepared in SQL. `Operations.import_gpx/1` replaces an attachment's routes in one transaction, then runs an `update_all` that sets `length_m` from `ST_Length(path)` on the line as uploaded and afterwards overwrites `path` with `ST_Simplify` output (Douglas-Peucker, about 5 m tolerance), so `length_m` reflects the uncompressed line. See [GPX Routes](../concepts/gpx-routes.md).
- `net_checkins.location_point` is a snapshot copy of a point (a member's QTH, an APRS report, a catalog or operation location), never a reference, so later edits to the source do not rewrite history (`SPEC.md` §7.17). `net_checkins.tactical_call_sign` is a snapshot in the same sense. `Net.aprs_filter_inputs/0` feeds net-location points and tracked station ids to the APRS filter.
- Web inputs become `%Geo.Point{coordinates: {lng, lat}, srid: 4326}` in `McEmcommWeb.MapHelpers`; note longitude comes first.

## Referential integrity

Foreign-key behaviour is chosen per relationship (`SPEC.md` §7.23):

- **`delete_all`** for owned children: tokens, recovery codes and additional emails of a user; `members.user_id`; positions and catalog join rows; `membership_audit.member_id`; `operation_locations`, attachments, attendance, RSVPs, routes (by both `operation_id` and `attachment_id`) and tactical call sign plan rows (both sides) of an operation; `sightings.asset_id`; `net_checkins.net_session_id`; OAuth codes and tokens by `user_id`. Deleting a user therefore removes their member profile and everything under it.
- **`nilify_all`** where history should survive the referent: `sightings.{user_id, member_id, operation_id, operation_location_id}`, `operation_attendance.sighting_id`, `net_sessions.{net_control_member_id, operation_id}`, `net_checkins.member_id`, `certifications.prerequisite_course_id`, and `users.merged_into_id`.
- **`nothing`** (the delete is blocked) where deletion would orphan authorship: `membership_audit.actor_user_id`, `operations.created_by_id`, `operation_attachments.uploaded_by_id`, and `net_sessions.started_by_member_id`.
- OAuth `client_id` on codes and tokens is a plain string, not a foreign key, because the optional static client configured from the environment has no row.

Beyond foreign keys the database enforces invariants that application code relies on:

- `member_positions` has a unique index on `position_id` alone, so every leadership position is single-holder as a database fact; assigning a held position is a takeover in one transaction. A member may hold several positions.
- Check constraints: `positions.sort_order_positive`, `operations.ends_at_after_starts_at`, `operation_attachments.description_not_empty`.
- Unique partial indexes: `members.call_sign` (where not null), `net_sessions.aprs_keyword` where `ended_at IS NULL` (an APRS packet routes to exactly one active net, while ended nets may reuse keywords), and `net_checkins (net_session_id, idempotency_key)` where the key is not null (retry-safe MCP check-ins; `NetCheckin.changeset/2` maps the index `net_checkins_idempotency_key_index` to "was already used on this net"). The tactical call sign plan adds two ordinary unique indexes (see above).
- `operation_attendance`, `operation_rsvps` and `operation_tactical_call_signs` are unique on `(operation_id, member_id)`; writers use `on_conflict: :nothing` (attendance), `{:replace, [:response, :note, :responded_at, :updated_at]}` (RSVPs) and `{:replace, [:tactical_call_sign, :updated_at]}` (the plan) so repeated scans, replies and edits are idempotent.
- Email uniqueness spans two tables (`SPEC.md` §7.29). `users.email` and `users_emails.email` each have a unique index; `User.email_changeset/3` additionally rejects an address present in `users_emails` with "has already been taken".

## Cast and mass-assignment rules

Changesets are role-specific: the schema exposes separate functions for self-service, admin and programmatic writes, and fields that confer privilege or are system-derived are never passed to `cast/3`. They are set with `Ecto.Changeset.change/2` from trusted context code. `SPEC.md` §7 states the rule and the moduledocs repeat it.

Fields that must never appear in `cast/3`:

| Field | How it is written instead |
|---|---|
| `users.is_admin` | `User.admin_changeset/1` via `Accounts.promote_to_admin/1`, reached by `McEmcomm.Release.promote_admin/1` from the release. |
| `users.totp_secret`, `totp_confirmed_at`, `totp_last_used_at` and users recovery codes | Set only on confirmed enrollment or by `Accounts.disable_totp/1` (`Release.disable_totp/1`). `totp_secret` and `hashed_password` are `redact: true`. |
| `users.deactivated_at`, `users.merged_into_id` | `User.deactivate_changeset/2` during account merge; it also clears the password and admin flag and swaps the email for a placeholder under `.invalid`. |
| `members.status` | `Member.status_changeset/2`, driven by the transition flow that also writes `membership_audit` in one `Ecto.Multi`. Invitations set `user_id` and `status` on the struct, never cast. |
| `net_sessions.net_control_member_id` | `NetSession.net_control_changeset/2` uses `change/2`; "the id is never cast from user input". |
| `net_checkins.aprs_call_sign` and the location snapshot on update | `NetCheckin.aprs_position_changeset/3` uses `change/2` to set `aprs_call_sign`, `location_name: "APRS"` and the point. `update_changeset/2` casts only `call_sign`, `tactical_call_sign` and `notes`; `member_id` is re-matched and the snapshot resolved in the context. |
| `sightings.verified` | Admin-only, via `Sightings.verify/2`. The submitter's `submit/3` allow-lists `call_sign`, `note`, `claimed_responsibility`; `member_id`, `operation_id`, `operation_location_id` are resolved server-side. |
| `sightings.user_id` | `visit_changeset/2` does not cast it; `Sightings.record_visit/2` sets it from the logged-in user. It is `nil` only for rows that predate the login requirement or whose account was later deleted (`nilify_all`). |
| `operation_routes` (every field) | `OperationRoute.changeset/1` casts nothing; only `Operations.import_gpx/1` and `copy_operation/3` build rows. |
| `operation_tactical_call_signs.operation_id`, `member_id` | The context sets them; `OperationTacticalCallSign.changeset/2` casts only `tactical_call_sign`. |
| `member_courses.verified`, `member_certifications.verified` | Separate admin `verify_changeset/2`; the member-facing changesets do not cast it. |
| `oauth_clients.client_id`, `hashed_secret` | Set by `OAuth.Clients.register/1`; `Client.registration_changeset/2` casts only RFC 7591 metadata. |
| Every column of `oauth_authorization_codes` and `oauth_tokens` | Written only by the OAuth modules; stored as SHA-256 digests (`hashed_code`, `hashed_token`) and returned raw once. |
| `operation_rsvps.operation_id`, `member_id`, `responded_at` | Set by `Operations.rsvp/3`; only `response` and `note` are cast. |
| `users_emails.user_id` | Set by the context after a verified add-email token. |

Two clarifications keep this honest. First, the spec's general rule is "every `*_id` a context resolves itself": user-facing changesets (the profile form, the sighting submit form, the net form) take no ownership ids from params. The `SPEC.md` §7 intro lists the older changesets that still cast ids and requires their contexts to overwrite or allow-list caller input first (for example `Net.check_in/2` overwrites `net_session_id`, `member_id`, `recorded_at` and the location snapshot); new schemas must not cast such ids. A few internal changesets do cast ids (for example `MemberCourse.member_changeset/2`, `NetCheckin.changeset/2` with `net_session_id` and `member_id`, `NetSession.changeset/2` with `started_by_member_id`, `Operation.changeset/2` with `created_by_id`) because the calling context builds those attrs from trusted state, so when exposing a new form do not forward raw params into them. Second, normalization lives in changesets: call signs are trimmed and upcased, blank emergency-contact values become `nil`, and a partial emergency contact requires name and phone.

When adding a column, decide first whether any user can influence it. If it grants privilege, records a verification, or links ownership, write a dedicated `change/2`-based function and add a test that params cannot set it.

## Migration history

All migrations live in `priv/repo/migrations/`:

| Version | Purpose | Style |
|---|---|---|
| `20260831000000_create_initial_schema` | Squashed pre-launch baseline; enables `citext` and `postgis`; creates the schema in its intended shape. | Fresh install only; the app had no deployments when it was squashed. |
| `20260903111135_add_totp_to_users` | Nullable TOTP columns on `users` plus `users_recovery_codes`. | Additive; nullable columns are catalog-only. |
| `20260903140316_add_notify_on_new_member_to_positions` | `positions.notify_on_new_member`. | Additive. |
| `20260904000133_add_emergency_contact_to_members` | Three nullable emergency-contact columns. | Additive. |
| `20260905204308_create_oauth_tables` | `oauth_clients`, `oauth_authorization_codes`, `oauth_tokens`. | New tables, in-transaction indexes. |
| `20260905204309_add_idempotency_key_to_net_checkins` | Column plus partial unique index. | `concurrently: true`, outside a transaction. |
| `20260908185657_create_operation_rsvps` | RSVP table. | New table. |
| `20260927185812_add_user_emails_and_account_merge` | `users_emails` plus nullable `users.deactivated_at`, `merged_into_id`. | New table plus nullable columns. |
| `20260927203010_add_directory_name_index_to_members` | Partial index `members_directory_name_index` on `(name, id)` where `status = 'approved'`. | `concurrently: true`, outside a transaction. |
| `20261129210509_record_user_on_sightings` | Nullable `sightings.user_id` (the logged-in account that scanned the code); drops the five parsed user-agent columns. | Add and drop in one release: **not** expand-contract. |
| `20261129210510_index_sightings_user_id` | Index on `sightings.user_id`. | `concurrently: true`, outside a transaction. |
| `20261130000030_create_operation_routes` | `operation_routes` with `geography(MultiLineString,4326)` `path`, both foreign keys `delete_all`, btree indexes on `operation_id` and `attachment_id`. | New table only (§7.30, §31). |
| `20261130052333_add_tactical_call_signs` | Nullable unindexed `net_checkins.tactical_call_sign` (`citext`) plus the new `operation_tactical_call_signs` table with its unique indexes. | Nullable column the old code never reads, plus a new table whose indexes are built in-transaction; no contract step (§7.17, §7.31, §33). |

Every post-baseline migration except one is expand-only, through the latest two (`20261130000030` and `20261130052333`). The exception is `20261129210509_record_user_on_sightings`, which drops columns in the same release as the code that stopped using them. Its header says this was accepted only because no production database existed yet, and that the pattern must not be copied. `SPEC.md` §7.24 carries the authoritative history and says every later change must follow the expand-contract rules.

## Expand-contract policy

Old and new application versions run against the same database at once (`CONTRIBUTING.md` § Database & migrations still calls this blue-green). On the DigitalOcean stage droplet, `deploy/do/deploy.sh` builds the new release, runs the migrator while the previous release is still serving, and only then restarts `app.service`, so the old code always meets the new schema. If the build or migration fails the script exits before the restart and the old release keeps running. The rules are:

1. **Never change schema and dependent code in one step.** Ship an additive migration, roll out code that uses it, and only later ship a contracting migration (drop, rename, `NOT NULL`) once no old code runs.
2. **Indexes on live tables are built concurrently**, with `@disable_ddl_transaction true` and `@disable_migration_lock true`. Indexes on brand-new tables may be built inside the transaction because nothing reads them yet.
3. **CHECK constraints are added `NOT VALID`** and validated by `VALIDATE CONSTRAINT` in a later migration.
4. **Set `lock_timeout` / `statement_timeout`** for DDL that might be slow. Adding a nullable column with no default is catalog-only and needs none.
5. The default Ecto `migration_lock` (`:table_lock`) is kept; `:pg_advisory_lock` is opt-in through `config :mc_emcomm, McEmcomm.Repo, migration_lock: :pg_advisory_lock`.
6. **New columns must be safe for old code.** Old code must ignore new nullable columns and tables; the account-merge migration, for example, deactivates accounts through data the old code already honours rather than relying on the new flag alone.

### How migrations run

In production `McEmcomm.Release.migrate/0` loads the app, starts `:ssl`, and for each configured repo calls `Ecto.Migrator.run(repo, :up, all: true)` inside `Ecto.Migrator.with_repo/2`. It is the release command, wrapped by `rel/overlays/bin/migrate`, which `deploy/do/deploy.sh` calls after building the release. The stage database is a DigitalOcean managed PostgreSQL 17 cluster; because the application user is not a superuser there, `deploy/do/provision.sh` enables the `citext` and `postgis` extensions as the cluster admin, so the baseline migration finds them already present. Never run `mix ecto.migrate` on a production box. `Release.rollback/2` exists for emergencies, but a rollback of an expand step is only safe if the running code does not use it. The same module hosts operator commands (`promote_admin/1`, `disable_totp/1`) that touch the fields excluded from `cast/3`, run on the stage host with `bin/mc_emcomm eval '...'` after loading `/etc/mc-emcomm/app.env` (`DEPLOY.md` § Runbook).

In development, `mix setup` / `mix ecto.setup` creates, migrates and seeds. `priv/repo/seeds.exs` is idempotent and creates an admin, members, catalogs, operations and assets; it is the only source of the nine-seat positions catalog, because production ships `positions` empty and admins manage it at `/admin/positions`. Tests use the Ecto SQL Sandbox against the same PostGIS-enabled Postgres 17 (CI uses a `postgis/postgis:17-3.5` service container).

## Retention and privacy at the data layer

`sightings` is the one table with raw telemetry (IP, user agent, client hints, geolocation), alongside the `user_id` of the account that made the scan. `McEmcomm.RetentionScrubber` periodically applies `Sighting.scrub_changeset/1`, nulling those columns and stamping `scrubbed_at`; the horizon is `MC_EMCOMM_SIGHTING_RAW_RETENTION_DAYS` (default 90). Member-facing queries select only the submission columns of rows with a non-null `submitted_at`, while admin views return whole rows. `webhook_events` stores only the delivery id and event type.

## Safe-change checklist

- New table or nullable column: additive migration, no contract step needed; add indexes on live tables concurrently outside a transaction.
- Restricting or dropping something: split across two deployments.
- New point column: use `geography(Point,4326)`, the `Geo.PostGIS.Geometry` field type, and a GiST index only if it will be searched with `ST_DWithin` or `ST_Distance`.
- New foreign key: pick `delete_all`, `nilify_all` or `nothing` deliberately and update `SPEC.md` §7.23.
- New privileged or system-derived field: keep it out of `cast/3`.
- Update `SPEC.md` §7 and its migration history alongside the migration.
