---
type: domain concept
title: Operations, Locations, RSVPs and Attendance
description: How operations (events with a time window, visibility, named geofenced locations and attachments) are modelled, copied, shown to the public, members and admins, and how RSVPs (intent) differ from attendance (who showed up, by manual, asset check-in or admin source). Also covers the default-location catalog.
tags: [operations, rsvp, attendance, geofence, visibility, default-locations, liveview]
verified:
  - by: openwiki/0.9.0
    at: 2026-11-29T21:28:57.497Z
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
  - id: openwiki-source-7de049e05f636e87d84279f6
    resource: repo://lib/mc_emcomm/mcp/tools/mark_op_attendance.ex
  - id: openwiki-source-98602504c5faab17a07e96e3
    resource: repo://lib/mc_emcomm/mcp/tools/rsvp_op.ex
  - id: openwiki-source-f876933f57c8d63be4dc43b4
    resource: repo://lib/mc_emcomm/net.ex
  - id: openwiki-source-44a1ee6ac714bb94da35c5b8
    resource: repo://lib/mc_emcomm/operations.ex
  - id: openwiki-source-c4c96a120f7bb35bbe3041a3
    resource: repo://lib/mc_emcomm/operations/operation_attendance.ex
  - id: openwiki-source-bb6dd2d307c235cf89d665bc
    resource: repo://lib/mc_emcomm/operations/operation_location.ex
  - id: openwiki-source-6f0e8027f7eef0f58bf04f82
    resource: repo://lib/mc_emcomm/operations/operation_rsvp.ex
  - id: openwiki-source-6fc61b19d41881b9f75dd8c5
    resource: repo://lib/mc_emcomm/operations/operation.ex
  - id: openwiki-source-ed000add9b11fc12a00da059
    resource: repo://lib/mc_emcomm/sightings.ex
  - id: openwiki-source-b6c80bbe44e5870b3755cb2d
    resource: repo://test/mc_emcomm_web/live/operation_live/public_show_test.exs
generated: { by: "claude-code", at: "2026-11-29T21:28:57.497Z" }
---

# Operations, Locations, RSVPs and Attendance

An **operation** is a scheduled ARES/RACES event or exercise. Its `starts_at`..`ends_at` window drives almost every behavior: whether a net may be assigned to it, whether RSVPs are open, and whether a scanned asset can be geofence-matched to it. The domain lives in the `McEmcomm.Operations` context. The separate `McEmcomm.Locations` context holds the unrelated admin catalog of default map points.

## Data model

```mermaid
erDiagram
    OPERATION ||--o{ OPERATION_LOCATION : has
    OPERATION ||--o{ OPERATION_ATTACHMENT : has
    OPERATION ||--o{ OPERATION_RSVP : receives
    OPERATION ||--o{ OPERATION_ATTENDANCE : records
    MEMBER ||--o{ OPERATION_RSVP : submits
    MEMBER ||--o{ OPERATION_ATTENDANCE : attends
    SIGHTING |o--o{ OPERATION_ATTENDANCE : evidences
```

Caption: the operation aggregate and its member-linked children. RSVP and attendance each hold at most one row per operation and member.

- **Operation** (`operations`): title, optional description, a UTC window, `visibility` (`public` or `members`, default `members`) and `created_by`. The changeset requires title, window and creator, and rejects `ends_at` that is not strictly after `starts_at`.
- **OperationLocation**: a named `Geo.PostGIS.Geometry` point with `geofence_radius_m` (default 500, must be greater than 0), notes and a `position`. Names are unique within an operation and locations preload in `position` order.
- **OperationAttachment**: an object-storage `key`, filename, content type and a required non-empty description, plus the uploading user. The bytes live in object storage (see [Storage and Uploads](../architecture/storage-and-uploads.md)), not in the database.
- **OperationRsvp**: `response` of `yes`, `maybe` or `no`, an optional note (max 500 characters, blank trimmed to `nil`) and `responded_at`.
- **OperationAttendance**: a `source` of `manual`, `asset_checkin` or `admin`, `recorded_at`, and an optional `sighting_id` linking to the scan that produced it.

Deleting or merging members touches these tables: `McEmcomm.AccountMerge` moves a retired profile's attendance and RSVP rows to the survivor, but where both profiles already have a row for the same operation, the survivor's row stands and the other stays on the retired profile.

## RSVP versus attendance

The moduledocs draw the line explicitly: an RSVP is intent to attend, recorded before the operation ends; attendance is who actually showed up, RSVP or not. They are independent tables with no foreign key between them.

**RSVPs** (`Operations.rsvp/3`):
- Upsert on `[:operation_id, :member_id]`, replacing `response`, `note`, `responded_at` and `updated_at`, so a member holds one current answer.
- Only `response` and `note` are cast from user input. `operation_id`, `member_id` and `responded_at` are set by the context, so a client cannot RSVP on someone else's behalf by shaping params.
- Return `{:error, :operation_ended}` once `ends_at` is in the past (`ended?/2`). RSVPs may be made before the start and during the window. After the end, attendance is the record.
- `list_rsvps/1` sorts going, then maybe, then no, each group by member name. `rsvp_counts/1` always returns all three keys, with zero for empty ones.

**Attendance** (`Operations.record_attendance/4`) inserts with `on_conflict: :nothing` on `[:operation_id, :member_id]`. The first record wins and later calls with a different source are silently ignored. There are three producers:

| Source | Producer |
| --- | --- |
| `manual` | The "Mark my attendance" button on the member operation page, and the MCP tool `mark_op_attendance` (idempotent, requires an approved member). |
| `asset_checkin` | `Sightings.submit/3`, when a scanned asset's point geofence-matches an active operation location and the logged-in submitter's own member profile is approved (a typed call sign never selects the member). It carries `sighting_id` and the sighting's `submitted_at`. |
| `admin` | Declared in the schema's source list. No UI in the reviewed files writes it. |

```mermaid
flowchart TD
    A["Sighting form submitted"] --> B{"Sighting has a point?"}
    B -- no --> Z["No operation link"]
    B -- yes --> C["Operations.match_location(point, now)"]
    C -- nil --> Z
    C -- "location, operation" --> D["Sighting stores operation and location ids"]
    D --> E{"Matched member is approved?"}
    E -- no --> Z2["Sighting only"]
    E -- yes --> F["record_attendance source asset_checkin"]
    G["Member clicks Mark my attendance or MCP tool"] --> H["record_attendance source manual"]
    F --> I[("operation_attendance unique per op and member")]
    H --> I
```

Caption: the two code paths that write attendance. Duplicates for the same operation and member are dropped by the unique constraint.

## Geofence matching

`Operations.match_location(point, at)` is the bridge from [Geofencing and Sightings](geofencing-and-sightings.md) into this domain. It joins `operation_locations` to operations whose window contains `at`, filters by `ST_DWithin(l.point, point, l.geofence_radius_m)` (geography, meters), orders by `ST_Distance` and returns the single nearest `{location, operation}` or `nil`. Operations outside their window never match. The tests cover inside, outside, before-start, after-end and nearest-of-two cases (`test/mc_emcomm/operations_test.exs`).

Other window helpers: `active?/2` and `active_id?/2` (inclusive on both ends) and `list_operations(active_at: dt)`. `Net.assign_operation/2` uses `active_id?/1` to reject assigning a net to an operation that is not in progress. Net check-ins can also snapshot an operation location with a `"op:<id>"` reference. That reference resolves only if the location belongs to the session's own operation. See [Net Logger](net-logger.md).

## Creating, editing and copying (admin)

`AdminLive.OperationIndex` is a single LiveView with four live actions routed under `/admin/operations`: `:index`, `:new`, `:edit` and `:copy`. The `:admin` live session enforces `MemberAuth.on_mount(:require_admin)`, so the routes are unreachable for other tiers rather than just unlinked.

- **New**: the form creates only the operation, stamping `created_by_id` from the current user, then navigates to the edit page. Locations and attachments are added there.
- **Edit**: updates the operation. Admins add locations by clicking a map picker or typing coordinates (`point_selected` / `set_point`) and then submitting a name and radius (default 500 m). A blank name becomes `"Primary Site"` only when the operation has no locations yet. Otherwise the blank name fails validation. `Operations.create_operation_with_locations/2` applies the same single-unnamed-location default in one `Ecto.Multi` transaction.
- **Attachments**: uploads use a LiveView external upload. `presign_entry/2` builds a key under `operation-attachments` and presigns an S3 POST, so the browser uploads directly to storage. `save_attachment` then consumes the entry and inserts a row with a required description. A missing file produces "Choose a file first."
- **Delete**: operation, location and attachment deletions are event handlers. Location and attachment ids are looked up within the already-loaded operation, so an id from another operation is ignored.
- **Copy**: `/admin/operations/:id/copy` prefills title, description and visibility from the source and lists the locations and attachments that will be carried over. `Operations.copy_operation/3` runs in one transaction. It inserts the new operation (the window is never copied, so the admin must enter fresh times), clones every location, and for each attachment calls `Storage.copy_object/2` to a freshly built key before inserting the row, recording the copying admin as uploader. The two operations therefore never share a storage object, and deleting one operation's attachment cannot break the other. RSVPs and attendance are not copied. A failed insert rolls the database transaction back, but objects already copied in storage are not part of that transaction.

## Three views and existence leaks

| Audience | Routes | Behavior |
| --- | --- | --- |
| Public (anyone) | `/operations`, `/operations/:id` | Only `visibility: :public` operations are listed. The detail page shows title, window and description only. It shows no locations, attachments, RSVPs or attendance. |
| Approved members (and admins) | `/app/operations`, `/app/operations/:id` | All operations regardless of visibility, with a visibility badge, plus map, locations with geofence radius, attachments, RSVP form and counts, and attendance list. |
| Admin | `/admin/operations*` | Full CRUD, copy and attachment management. |

`OperationLive.PublicShow` treats "does not exist" and "exists but members-only" identically. Both the `Ecto.NoResultsError` rescue and the non-public check return `:error`, which flashes "That operation isn't public." and navigates to `/operations`. A visitor therefore cannot tell a private operation's id from a missing one. The tests assert the same redirect for both cases. The member detail page uses `get_operation!/1` and relies on the `:member` live session gate (approved members or admins), not on a per-operation check.

Public pages also feed SEO. The public show page builds a `meta_description` from the first 160 characters of the description, falling back to a generated sentence. `SeoController.sitemap` lists only public operations, using `updated_at` as `lastmod`, and responses carry a one-hour public cache header. Making an operation `members` removes it from the public list and the sitemap.

### Member page behavior

- RSVP controls render only for an `:approved` member. They show "RSVPs closed when the operation ended." after `ends_at`. The `rsvp` handler still calls `Operations.rsvp/3`, so an ended operation yields an error flash even if a stale form is submitted.
- Counts and the RSVP list are reassigned after every save. The member's own prior RSVP is found in the list and prefills the form.
- Attachment download uses a `download_attachment` event. The id is resolved against the operation's own preloaded attachments (unknown ids show "That attachment is no longer available."), then the socket redirects to `Storage.presign_download_url/1`, so downloads are short-lived signed URLs rather than public links.
- The map markers are built from location points and radii via `MapHelpers.markers_json/1`.
- Attendance entries list the member, call sign and source badge.

## Default-location catalog

`McEmcomm.Locations` is a small admin CRUD context for `DefaultLocation` records: unique `name`, a `point` and an integer `position`, listed by `position` then `name`. They are edited in `AdminLive.DefaultLocationIndex` at `/admin/locations`. Their role is to be named map points, such as county rally points, that a net check-in can snapshot as its location. `Net` resolves a client-supplied `"default:<id>"` reference server-side, and an unparseable or unknown id yields an empty location instead of an error. Default locations are not tied to any operation and take no part in geofence matching. See [Catalogs and Content](catalogs-and-content.md) for the other admin-managed catalogs.

## Programmatic access

The MCP connector exposes parallel tools (`list_ops`, `get_op`, `create_op`, `update_op`, `delete_op`, `add_op_location`, `remove_op_location`, `list_op_rsvps`, `list_op_attendance`, `rsvp_op`, `mark_op_attendance`). They call the same context functions, so the same rules apply, including the ended-operation RSVP refusal and the idempotent attendance insert.

## Operational notes and gotchas

- Window comparison is inclusive at both ends for `active?`, matching and `active_at` filters. `ended?` is true only strictly after `ends_at`.
- Admin attachment saving trusts the client-reported filename and content type. The storage key is generated server-side from the filename.
- To add a new attendance source, extend `OperationAttendance.@sources` (an `Ecto.Enum`, so the stored values are constrained), then call `record_attendance/4`. Remember that the first write per operation and member wins.
- A new visibility value must be added to `Operation.@visibilities` and reviewed against every public query (`PublicIndex`, `PublicShow`, the sitemap), since each filters on `:public` explicitly.
- Tests: `test/mc_emcomm/operations_test.exs` (geofence, active filter, copy, RSVP), `test/mc_emcomm_web/live/operation_live/*` (public redirect, member RSVP) and `test/mc_emcomm_web/live/admin_live/operation_index_test.exs`.
