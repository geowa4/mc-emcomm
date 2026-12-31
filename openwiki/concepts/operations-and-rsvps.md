---
type: domain concept
title: Operations and RSVPs
description: How operations (events with a time window, visibility, geofenced locations, attachments, GPX routes and planned tactical call signs) are modelled, copied, shown to the public, members and admins, and how RSVPs (intent) differ from attendance (who showed up). Also covers the nearest-stations view, account-merge behavior and the default-location catalog.
tags: [operations, rsvp, attendance, geofence, visibility, routes, tactical-call-signs, nearest-stations, default-locations, liveview]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-31T20:05:15.603Z
sources:
  - id: openwiki-source-489db8c9861c2ae8b22d0c19
    resource: repo://lib/mc_emcomm_web/controllers/seo_controller.ex
  - id: openwiki-source-69480306046e3db56bbb216f
    resource: repo://lib/mc_emcomm_web/live/admin_live/operation_index.ex
  - id: openwiki-source-2394cd245f5896c8bf98a43c
    resource: repo://lib/mc_emcomm_web/live/operation_live/index.ex
  - id: openwiki-source-b885bb62b24305f413875057
    resource: repo://lib/mc_emcomm_web/live/operation_live/public_index.ex
  - id: openwiki-source-64ceb1e2a575c7da76ad1f00
    resource: repo://lib/mc_emcomm_web/live/operation_live/public_show.ex
  - id: openwiki-source-0f243c1a2a57ae93a8bc63fe
    resource: repo://lib/mc_emcomm_web/live/operation_live/show.ex
  - id: openwiki-source-291e64a593dcc1d316bf823a
    resource: repo://lib/mc_emcomm_web/member_auth.ex
  - id: openwiki-source-c440261b7012131fce595b92
    resource: repo://lib/mc_emcomm_web/router.ex
  - id: openwiki-source-4f255826505d5fae0dd240c4
    resource: repo://lib/mc_emcomm/account_merge.ex
  - id: openwiki-source-14d03e67138046fd18cee031
    resource: repo://lib/mc_emcomm/locations.ex
  - id: openwiki-source-763bc2b19d6a660f785fcd46
    resource: repo://lib/mc_emcomm/locations/default_location.ex
  - id: openwiki-source-7b7f399cd7389c6609d18a07
    resource: repo://lib/mc_emcomm/mcp/tools/copy_op.ex
  - id: openwiki-source-7de049e05f636e87d84279f6
    resource: repo://lib/mc_emcomm/mcp/tools/mark_op_attendance.ex
  - id: openwiki-source-0cd7d01eecd5385fcd454e48
    resource: repo://lib/mc_emcomm/mcp/tools/record_op_attendance.ex
  - id: openwiki-source-98602504c5faab17a07e96e3
    resource: repo://lib/mc_emcomm/mcp/tools/rsvp_op.ex
  - id: openwiki-source-c7705608fa0209e439d44eab
    resource: repo://lib/mc_emcomm/mcp/tools/update_op_location.ex
  - id: openwiki-source-68120bc981fe8db39036d319
    resource: repo://lib/mc_emcomm/members.ex
  - id: openwiki-source-f876933f57c8d63be4dc43b4
    resource: repo://lib/mc_emcomm/net.ex
  - id: openwiki-source-44a1ee6ac714bb94da35c5b8
    resource: repo://lib/mc_emcomm/operations.ex
  - id: openwiki-source-5ea79ad392af5dd09ebf5051
    resource: repo://lib/mc_emcomm/operations/operation_attachment.ex
  - id: openwiki-source-c4c96a120f7bb35bbe3041a3
    resource: repo://lib/mc_emcomm/operations/operation_attendance.ex
  - id: openwiki-source-bb6dd2d307c235cf89d665bc
    resource: repo://lib/mc_emcomm/operations/operation_location.ex
  - id: openwiki-source-6f0e8027f7eef0f58bf04f82
    resource: repo://lib/mc_emcomm/operations/operation_rsvp.ex
  - id: openwiki-source-8d0e7f872e28b07c8d70994c
    resource: repo://lib/mc_emcomm/operations/operation_tactical_call_sign.ex
  - id: openwiki-source-6fc61b19d41881b9f75dd8c5
    resource: repo://lib/mc_emcomm/operations/operation.ex
  - id: openwiki-source-ed000add9b11fc12a00da059
    resource: repo://lib/mc_emcomm/sightings.ex
  - id: openwiki-source-e686eefac9f35141f04194ef
    resource: repo://lib/mc_emcomm/tactical_call_sign.ex
  - id: openwiki-source-b6c80bbe44e5870b3755cb2d
    resource: repo://test/mc_emcomm_web/live/operation_live/public_show_test.exs
  - id: openwiki-source-d2f098ea0773d0e503617803
    resource: repo://test/mc_emcomm/audit_fixes_test.exs
  - id: openwiki-source-3886ecf80aacdfd396b6706f
    resource: repo://test/mc_emcomm/mcp/update_op_location_tool_test.exs
generated: { by: "claude-code", at: "2026-12-31T20:05:15.603Z" }
---

# Operations and RSVPs

An **operation** is a scheduled ARES/RACES event or exercise. Its `starts_at`..`ends_at` window drives almost every behavior: whether a net may be assigned to it, whether RSVPs are open, and whether a scanned asset can be geofence-matched to it. The domain lives in the `McEmcomm.Operations` context. The separate `McEmcomm.Locations` context holds the unrelated admin catalog of default map points.

Two feature areas hang off an operation and have their own pages: [GPX routes](gpx-routes.md) (routes drawn from `.gpx` attachments) and tactical call signs with nearest stations (summarized below, because the member page and the net logger both consume them).

## Data model

```mermaid
erDiagram
    OPERATION ||--o{ OPERATION_LOCATION : has
    OPERATION ||--o{ OPERATION_ATTACHMENT : has
    OPERATION_ATTACHMENT ||--o{ OPERATION_ROUTE : "read into"
    OPERATION ||--o{ OPERATION_RSVP : receives
    OPERATION ||--o{ OPERATION_ATTENDANCE : records
    OPERATION ||--o{ OPERATION_TACTICAL_CALL_SIGN : plans
    MEMBER ||--o{ OPERATION_RSVP : submits
    MEMBER ||--o{ OPERATION_ATTENDANCE : attends
    MEMBER ||--o{ OPERATION_TACTICAL_CALL_SIGN : "is named by"
    SIGHTING |o--o{ OPERATION_ATTENDANCE : evidences
```

Caption: the operation aggregate and its member-linked children. RSVP, attendance and planned tactical call sign each hold at most one row per operation and member.

- **Operation** (`operations`): title, optional description, a UTC window, `visibility` (`public` or `members`, default `members`) and `created_by`. The changeset requires title, window and creator, and rejects `ends_at` that is not strictly after `starts_at` ("must be after the start time"). The creator is fixed at creation: `Operations.update_operation/2` drops any `created_by_id` change. `Operations.get_operation!/1` preloads locations (by `position`), attachments (by id), routes, attendance, RSVPs and tactical call signs with their members.
- **OperationLocation**: a named `Geo.PostGIS.Geometry` point with `geofence_radius_m` (default 500, must be greater than 0), notes and a `position`. Names are unique within an operation and locations preload in `position` order. `Operations.update_operation_location/2` edits one in place and drops any `operation_id` change, so a location never moves to another operation.
- **OperationAttachment**: an object-storage `key`, filename, content type and a required non-empty description, plus the uploading user. The bytes live in object storage (see [Storage and Uploads](../architecture/storage-and-uploads.md)), not in the database.
- **OperationRoute**: a simplified line read from a GPX attachment; see [GPX routes](gpx-routes.md).
- **OperationRsvp**: `response` of `yes`, `maybe` or `no`, an optional note (max 500 characters, counted by the changeset; the column is `text`; blank trimmed to `nil`) and `responded_at`.
- **OperationAttendance**: a `source` of `manual`, `asset_checkin` or `admin`, `recorded_at`, and an optional `sighting_id` linking to the scan that produced it.
- **OperationTacticalCallSign**: the tactical name planned for one member on the operation (see below).

Merging members touches these tables. `McEmcomm.AccountMerge` moves a retired profile's attendance, RSVP and planned tactical call sign rows to the survivor, but where both profiles already have a row for the same operation, the survivor's row stands and the other stays on the retired profile. The same step re-points sightings, net check-ins and net sessions unconditionally.

## RSVP versus attendance

The moduledocs draw the line explicitly: an RSVP is intent to attend, recorded before the operation ends; attendance is who actually showed up, RSVP or not. They are independent tables with no foreign key between them.

**RSVPs** (`Operations.rsvp/3`):
- Upsert on `[:operation_id, :member_id]`, replacing `response`, `note`, `responded_at` and `updated_at`, so a member holds one current answer.
- Only `response` and `note` are cast from user input. `operation_id`, `member_id` and `responded_at` are set by the context, so a client cannot RSVP on someone else's behalf by shaping params.
- Return `{:error, :operation_ended}` once `ends_at` is in the past (`ended?/2`), judged from the row in the database, since the window may have changed after the page was opened. RSVPs may be made before the start and during the window. After the end, attendance is the record.
- `list_rsvps/1` sorts going, then maybe, then no, each group by member name. `rsvp_counts/1` always returns all three keys, with zero for empty ones.

**Attendance** (`Operations.record_attendance/4`) inserts with `on_conflict: :nothing` on `[:operation_id, :member_id]`. The first record wins and later calls with a different source are silently ignored. Before the operation starts it answers `{:error, :not_started}`; after the end it stays open, for whoever records theirs late. There are three producers:

| Source | Producer |
| --- | --- |
| `manual` | The "Mark my attendance" button on the member operation page, and the MCP tool `mark_op_attendance` (idempotent, requires an approved member). |
| `asset_checkin` | `Sightings.submit/3`, when a scanned asset's point geofence-matches an active operation location and the logged-in submitter's own member profile is approved (the form names nobody, so it cannot credit another member). It carries `sighting_id` and the sighting's `submitted_at`. |
| `admin` | An administrator recording another member: the `#attendance-form` on the member operation page (once the operation has started) and the `record_op_attendance` MCP tool. The member must be approved, otherwise `{:error, :not_approved}`. A member already recorded keeps the first record and source. |

```mermaid
flowchart TD
    A["Sighting form submitted"] --> B{"Sighting has a point?"}
    B -- no --> Z["No operation link"]
    B -- yes --> C["Operations.match_location(point, now)"]
    C -- nil --> Z
    C -- "location, operation" --> D["Sighting stores operation and location ids"]
    D --> E{"Submitter's member is approved?"}
    E -- no --> Z2["Sighting only"]
    E -- yes --> F["record_attendance source asset_checkin"]
    I2["Admin records another member"] --> I
    G["Member clicks Mark my attendance or MCP tool"] --> H["record_attendance source manual"]
    F --> I[("operation_attendance unique per op and member")]
    H --> I
```

Caption: the code paths that write attendance. Duplicates for the same operation and member are dropped by the unique constraint.

The attendance form is hidden from non-admins, but any member could send its event, so the `record_attendance` handler also matches on `admin?` and refuses anyone else.

## Radio plan

An operation has at most one ICS 205 radio plan (`has_one :radio_plan`, preloaded with its channels). The member page links to it once it exists, and the admin edit page links to the editor. Copying an operation does not copy the plan. See [Frequencies and Radio Plans](frequencies-and-radio-plans.md).

## Geofence matching

`Operations.match_location(point, at)` is the bridge from [Geofencing and Sightings](geofencing-and-sightings.md) into this domain. It joins `operation_locations` to operations whose window contains `at`, filters by `ST_DWithin(l.point, point, l.geofence_radius_m)` (geography, meters), orders by `ST_Distance` and returns the single nearest `{location, operation}` or `nil`. Operations outside their window never match. The tests cover inside, outside, before-start, after-end and nearest-of-two cases (`test/mc_emcomm/operations_test.exs`).

Other window helpers: `active?/2` and `active_id?/2` (inclusive on both ends) and `list_operations(active_at: dt)`. `Net.assign_operation/2` validates with `active_id?/1`, so a net can only be assigned to an operation that is in progress ("must be in progress"), and an assignment to a net that has already ended returns `{:error, :ended}`. Net check-ins can also snapshot an operation location with a `"op:<id>"` reference. That reference resolves only if the location belongs to the session's own operation; `"default:<id>"` resolves a default-catalog location, and an unknown or foreign id yields an empty location rather than an error. See [Net Logger](net-logger.md).

## Tactical call signs

A tactical call sign is the name a station goes by for an operation or net (for example `SAG1` or `Rest Stop 2`) instead of the operator's own call sign. `McEmcomm.TacticalCallSign` normalizes it (trim, collapse inner whitespace, blank becomes `nil`), compares case-insensitively and bounds it at 32 characters.

- **Plan.** `Operations.set_tactical_call_sign/3` plans one for a member on an operation, replacing any earlier one; a blank value deletes the plan row. A unique index (`operation_tactical_call_signs_sign_index`) keeps a name on one member per operation, and a second unique constraint keeps one plan per member. Only the tactical text is cast from input; the context sets operation and member. Helper reads are `list_tactical_call_signs/1`, `tactical_call_signs_by_member/1` and `planned_tactical_call_sign/2`.
- **Admin editing.** On the edit page of `AdminLive.OperationIndex`, an admin picks an approved member and enters a name (`set_tactical`); `remove_tactical` clears one. A member id that is not in the approved list, or a blank name, flashes "Choose a member and enter a tactical call sign."
- **Use on nets.** The plan is a default, copied onto check-ins. In `Net.check_in/2` a station takes an explicit tactical call sign, else the one from its last stint on this net, else the one planned for the matched member on the net's operation. A carried-over name that another open station has since taken is dropped rather than refused, while an explicit one already held by another station is rejected. `Net.assign_operation/2` also applies the plan to open check-ins that have no tactical call sign yet and whose member is in the plan (skipping names already held). Changing the plan later never renames a station already on the air.
- **Display.** The member operation page lists the plan and shows each RSVP's tactical badge; the nearest-stations lists lead with it.

## Nearest stations

The member operation page offers a "Nearest stations" button on each location (`OperationLive.Show`, `nearest` event; a second click on the same location closes the list). What it ranks depends on whether a net is on the air:

- **Nets on the air for the operation** (`Net.list_active_sessions_for_operation/1`, newest first): `Net.nearest_stations/3` ranks their open check-ins that carry a position by `ST_Distance` (geography, meters), ties by call sign, at most 10. A call sign with several open check-ins counts once, at its most recent, and positionless stations are reported as `unlocated_count`. The page lists the source nets with links.
- **No net on the air:** it falls back to `Members.nearest_members/2`, approved members ranked by home location (`qth_point`), ties by name then id, again at most 10 with an unlocated count.

`Net.nearest_for_operation/3` makes this choice for both the page and the MCP `nearest_stations` tool.

The page subscribes to each active net's topic and re-ranks on `:checkin_added` and `:checkin_updated`; `:nets_changed` reasons `:session_started`, `:session_ended` and `:operation` refresh which nets are followed (via `ActiveNet.attach_before/3`) and unsubscribes from nets that left the list. The `nearest_stations` component in `MapComponents` renders either shape as a text list in an `aria-live` region. The net page (`NetLive.Show`) reuses the station ranking, choosing the target through `Net.nearest_target/2`, which resolves `default:<id>` and own-operation `op:<id>` references only; it has no home-location fallback.

## Creating, editing and copying (admin)

`AdminLive.OperationIndex` is a single LiveView with four live actions routed under `/admin/operations`: `:index`, `:new`, `:edit` and `:copy`. The `:admin` live session enforces `MemberAuth.on_mount(:require_admin)`, so the routes are unreachable for other tiers rather than just unlinked.

- **New**: the form creates only the operation, stamping `created_by_id` from the current user, then navigates to the edit page. Locations, attachments and tactical call signs are added there.
- **Edit**: updates the operation. Admins add locations by clicking a map picker or typing coordinates (`point_selected` / `set_point`) and then submitting a name and radius (default 500 m). A blank name becomes `"Primary Site"` only when the operation has no locations yet. Otherwise the blank name fails the required-name validation, as does a missing point or a radius below 1. `Operations.create_operation_with_locations/2` applies the same default, only when exactly one unnamed location is given, in one `Ecto.Multi` transaction.
- **Attachments**: uploads use a LiveView external upload. `presign_entry/2` builds a key under `operation-attachments` and presigns an S3 POST, so the browser uploads directly to storage. `save_attachment` then consumes the entry and inserts a row with a required description. A missing file produces "Choose a file first." A saved `.gpx` file is read immediately into routes and offers its waypoints as candidate locations (all selectable, default radius 500 m; names already used are disabled); "Read GPX again" repeats it. Details are in [GPX routes](gpx-routes.md).
- **Delete**: operation, location and attachment deletions are event handlers. Location and attachment ids are looked up within the already-loaded operation, so an id from another operation is ignored. Deleting a GPX attachment removes the routes drawn from it.
- **Copy**: `/admin/operations/:id/copy` prefills title, description and visibility from the source and lists the locations and attachments that will be carried over. `Operations.copy_operation/3` runs in one `Ecto.Multi` transaction. It inserts the new operation (the window is never copied, so the admin must enter fresh times; without a valid window the call returns the operation changeset error and nothing is created), clones every location, and for each attachment calls `Storage.copy_object/2` to a freshly built key before inserting the row, recording the copying admin as uploader. It then copies the routes as stored (the GPX file is not read again), attached to the copied attachments. The two operations therefore never share a storage object, and deleting one operation's attachment cannot break the other. RSVPs, attendance and planned tactical call signs are not copied. A failed insert rolls the database transaction back, but objects already copied in storage are not part of that transaction.

## Three views and existence leaks

| Audience | Routes | Behavior |
| --- | --- | --- |
| Public (anyone) | `/operations`, `/operations/:id` | Only `visibility: :public` operations are listed. The detail page shows title, window and description, plus a "Member View" button (`#member-view-link`) shown to everyone, which opens `/app/operations/:id` by way of login when needed. It shows no locations, attachments, routes, RSVPs or attendance. |
| Approved members (and admins) | `/app/operations`, `/app/operations/:id` | All operations regardless of visibility, with a visibility badge, plus map (locations with geofence circles, and routes), locations, routes list, attachments, tactical call signs, RSVP form and counts, and attendance list. |
| Admin | `/admin/operations*` | Full CRUD, copy, attachment, GPX and tactical call sign management. |

`OperationLive.PublicShow` treats "does not exist" and "exists but members-only" identically. A members-only id, an unknown id and an id that is not an integer all return `:error` from `fetch_public_operation/1`, which flashes "That operation isn't public." and navigates to `/operations`. A visitor therefore cannot tell a private operation's id from a missing one. The tests assert the same redirect for each case, and that a public operation with imported GPX routes still shows no route list or `data-routes` map. An administrator's member page also carries an "Admin View" link to the edit page. The member detail page uses `get_operation!/1` and relies on the `:member` live session gate (approved members or admins), not on a per-operation check.

Public pages also feed SEO. The public show page builds a `meta_description` from the first 160 characters of the description, falling back to a generated sentence. `SeoController.sitemap` lists only public operations, using `updated_at` as `lastmod`, and responses carry a one-hour public cache header. Making an operation `members` removes it from the public list and the sitemap.

### Member page behavior

- RSVP controls render only for an `:approved` member while the operation is open. They show "RSVPs closed when the operation ended." after `ends_at`. The `rsvp` handler still calls `Operations.rsvp/3`, so an ended operation yields an error flash and a reloaded page even if a stale form is submitted.
- "Mark my attendance" appears once the operation has started; an earlier attempt from a stale page is answered with "That operation hasn't started yet."
- Counts and the RSVP list are reassigned after every save. The member's own prior RSVP is found in the list and prefills the form.
- Attachment download uses a `download_attachment` event. The id is resolved against the operation's own preloaded attachments (unknown ids show "That attachment is no longer available."), then the socket redirects to `Storage.presign_download_url/1`, so downloads are short-lived signed URLs rather than public links.
- The map markers are built from location points and radii via `MapHelpers.markers_json/1`; routes use `MapHelpers.routes_json/1`.
- Attendance entries list the member, call sign and source badge.

## Default-location catalog

`McEmcomm.Locations` is a small admin CRUD context for `DefaultLocation` records: unique `name`, a `point` and an integer `position`, listed by `position` then `name`. They are edited in `AdminLive.DefaultLocationIndex` at `/admin/locations`. Their role is to be named map points, such as county rally points, that a net check-in can snapshot as its location. `Net` resolves a client-supplied `"default:<id>"` reference server-side, and an unparseable or unknown id yields an empty location instead of an error. Default locations are not tied to any operation and take no part in geofence matching. See [Catalogs and Content](catalogs-and-content.md) for the other admin-managed catalogs.

## Programmatic access

The MCP connector exposes parallel tools (`list_ops`, `get_op`, `create_op`, `copy_op`, `update_op`, `delete_op`, `add_op_location`, `update_op_location`, `remove_op_location`, `list_op_rsvps`, `list_op_attendance`, `rsvp_op`, `mark_op_attendance`, `record_op_attendance`, `set_op_tactical_call_sign`, `list_op_routes` and `get_op_attachment_url`, and `list_op_waypoints` and `import_op_waypoints` for [GPX waypoints](gpx-routes.md)). They call the same context functions, so the same rules apply, including the ended-operation RSVP refusal, the refusal of attendance before the start, and the idempotent attendance insert.

- `copy_op` (administrators) calls `copy_operation/3`. `starts_at` and `ends_at` are required; title, description and visibility are the source's unless given.
- `update_op_location` (administrators) changes the name, point, radius, notes or position of a location and keeps its id. Only the fields sent change. Sightings and check-ins already recorded are not re-matched or moved.
- Attachments can be neither uploaded nor deleted through the connector.

## Operational notes and gotchas

- Window comparison is inclusive at both ends for `active?`, matching and `active_at` filters. `ended?` is true only strictly after `ends_at`.
- Admin attachment saving trusts the client-reported filename and content type (a missing type is replaced for `.gpx` and unknown files). The storage key is generated server-side from the filename.
- To add a new attendance source, extend `OperationAttendance.@sources` (an `Ecto.Enum`, so the stored values are constrained), then call `record_attendance/4`. Remember that the first write per operation and member wins.
- A new visibility value must be added to `Operation.@visibilities` and reviewed against every public query (`PublicIndex`, `PublicShow`, the sitemap), since each filters on `:public` explicitly.
- A new per-member, per-operation table should be added to `AccountMerge.move_activity/2`, which lists attendance, RSVPs and tactical call signs explicitly.
- Tests: `test/mc_emcomm/operations_test.exs` (geofence, active filter, copy, GPX import, RSVP, tactical call signs), `test/mc_emcomm_web/live/operation_live/*` (public redirect, member RSVP and display), `test/mc_emcomm_web/live/admin_live/operation_index_test.exs`, and the merge test that keeps the survivor's own reply.
