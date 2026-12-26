---
type: concept
title: GPX routes on operations
description: How a .gpx operation attachment is parsed on save into simplified operation_routes lines and waypoint suggestions, copied with operations, shown to members only on the operation map, and exposed through the list_op_routes, list_op_waypoints and import_op_waypoints MCP tools.
tags: [gpx, operations, routes, maps, postgis, mcp]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-26T20:26:10.408Z
sources:
  - id: openwiki-source-3087b38fd88ba535db49bcc0
    resource: repo://assets/js/hooks/leaflet_map.js
  - id: openwiki-source-69480306046e3db56bbb216f
    resource: repo://lib/mc_emcomm_web/live/admin_live/operation_index.ex
  - id: openwiki-source-5072876b4fb64b20f7a51c19
    resource: repo://lib/mc_emcomm_web/live/map_helpers.ex
  - id: openwiki-source-64ceb1e2a575c7da76ad1f00
    resource: repo://lib/mc_emcomm_web/live/operation_live/public_show.ex
  - id: openwiki-source-0f243c1a2a57ae93a8bc63fe
    resource: repo://lib/mc_emcomm_web/live/operation_live/show.ex
  - id: openwiki-source-32c3c5b83ed615b5957ff1e0
    resource: repo://lib/mc_emcomm/gpx.ex
  - id: openwiki-source-0a1fdf8b9cf5380a82a5b222
    resource: repo://lib/mc_emcomm/gpx/handler.ex
  - id: openwiki-source-7dba0f70d4da7271b53b921c
    resource: repo://lib/mc_emcomm/mcp/tools/import_op_waypoints.ex
  - id: openwiki-source-f1de90c8c172f14e39eacd45
    resource: repo://lib/mc_emcomm/mcp/tools/list_op_routes.ex
  - id: openwiki-source-26b458bc869f82c919ba30be
    resource: repo://lib/mc_emcomm/mcp/tools/present.ex
  - id: openwiki-source-dc4ae283b51cb859acc6d116
    resource: repo://lib/mc_emcomm/mcp/tools/waypoints.ex
  - id: openwiki-source-44a1ee6ac714bb94da35c5b8
    resource: repo://lib/mc_emcomm/operations.ex
  - id: openwiki-source-bb6dd2d307c235cf89d665bc
    resource: repo://lib/mc_emcomm/operations/operation_location.ex
  - id: openwiki-source-576ccf87137431d982546b3e
    resource: repo://priv/repo/migrations/20260831000000_create_initial_schema.exs
  - id: openwiki-source-b6c80bbe44e5870b3755cb2d
    resource: repo://test/mc_emcomm_web/live/operation_live/public_show_test.exs
  - id: openwiki-source-0cb922f97831c3013e955e2d
    resource: repo://test/mc_emcomm/gpx_test.exs
  - id: openwiki-source-4bfe8defae8b996894b5322f
    resource: repo://test/mc_emcomm/mcp/tools_test.exs
  - id: openwiki-source-9f05fb0514367a4b7893f24a
    resource: repo://test/mc_emcomm/operations_test.exs
generated: { by: "claude-code", at: "2026-12-26T20:26:10.408Z" }
---

# GPX routes on operations

An administrator can attach a GPX file to an [operation](./operations-and-rsvps.md) (a ride or race course, for example). The file stays an ordinary attachment, but saving it also **reads** it: every track or route in it becomes an `operation_routes` row drawn on the operation map, and every waypoint is offered as a candidate location. The feature is referred to as §31 in the source.

| Piece | Responsibility |
| --- | --- |
| `McEmcomm.Gpx` and `McEmcomm.Gpx.Handler` | Pure parsing of XML into routes and waypoints; no database or storage access. |
| `McEmcomm.Operations` (`import_gpx/1`, `read_waypoints/1`, `import_waypoints/3`, `copy_operation/3`, `delete_operation_attachment/1`) | Reads the stored object, persists and simplifies routes, names waypoints, copies routes. |
| `McEmcomm.Operations.OperationRoute` | Ecto schema for one drawn line. |
| `McEmcommWeb.AdminLive.OperationIndex` | Admin upload UI that triggers the read and the waypoint picker. |
| `McEmcommWeb.MapHelpers`, `OperationLive.Show`, `leaflet_map.js` | Member-facing map and text list. |
| `McEmcomm.MCP.Tools.ListOpRoutes` | Read-only MCP listing of routes. |
| `McEmcomm.MCP.Tools.ListOpWaypoints`, `ImportOpWaypoints`, and their shared `Waypoints` | Admin-only MCP listing and import of waypoints. |

## Lifecycle

```mermaid
flowchart TD
    A["Admin saves a .gpx attachment"] --> B["Operations.import_gpx/1"]
    B --> C{"Object readable?"}
    C -- no --> E1["error unavailable: routes untouched"]
    C -- yes --> D{"Valid GPX?"}
    D -- no --> E2["error invalid_gpx: routes untouched"]
    D -- yes --> F["Replace this attachment's routes in one transaction"]
    F --> G["Measure length, then simplify path"]
    F --> H["Return named waypoints, not saved"]
    H --> I["Admin picks waypoints: import_waypoints/3 creates locations"]
    J["Copy operation"] --> K["Routes copied as stored onto copied attachments"]
    L["Delete attachment"] --> M["Routes deleted by cascade"]
```

Caption: from upload to stored routes, with the failure paths that leave existing routes alone.

- **Created with the attachment.** In the admin operation editor, `attachment_saved/2` checks `Operations.gpx_attachment?/1` (a case-insensitive `.gpx` extension on the file name, via `Gpx.gpx_filename?/1`) and calls `read_gpx/2` right after the upload is recorded. Browsers report no content type for `.gpx`, so the presign step substitutes `application/gpx+xml` (and `application/octet-stream` for other unknown files). Other attachments are only listed.
- **Re-read on demand.** A "Read GPX again" button on each GPX attachment re-runs the same import. Because the import replaces the attachment's routes, repeating it yields the same routes and is also how an admin gets the waypoint list back after dismissing it.
- **Deleted with the attachment.** `operation_routes.attachment_id` and `operation_id` are `ON DELETE CASCADE` foreign keys (created by the baseline migration `20260831000000_create_initial_schema.exs`), so `delete_operation_attachment/1` simply deletes the attachment and its routes go with it. The delete confirmation names the routes for GPX files.
- **Copied on duplicate.** `copy_operation/3` preloads `:routes` and, inside the same `Ecto.Multi` transaction as locations and attachments, inserts each route against the *copied* attachment (mapping old to new attachment ids). The file is **not** re-read or re-simplified: name, position, `path`, and `length_m` are copied as stored. Each attachment object is copied to a fresh storage key (see [Storage and uploads](../architecture/storage-and-uploads.md)), and the source operation's routes are untouched.

## Parsing

`Gpx.parse/1` reads GPX 1.0/1.1 with the Saxy SAX parser, so there is no DTD processing, no external entity expansion, and no atoms are created from element names (element names are compared as strings; a test checks that DTD entities are not expanded). `Handler` keeps an element stack and only reads:

- `trk` (each `trkseg` stays a separate line, so a recording gap is not drawn as a straight line) and `rte` (one line) as routes;
- `wpt` as waypoints, with `name` and `desc`.

Rules worth knowing:

- Only a `name`/`desc` that is a direct child of `trk`, `rte`, or `wpt` counts; route-point names and extension text are ignored. Blank names become `nil`.
- Elevation, timestamps, and extensions (heart rate, cadence) are never read.
- A point with missing, malformed, or out-of-range `lat`/`lon` is skipped. A segment with fewer than two points is dropped, and a route left with no segments is dropped.
- Namespace-prefixed elements (`gpx:trkpt`) and a leading byte-order mark are accepted.
- Anything that is not well-formed XML with a `gpx` root returns `{:error, :invalid_gpx}`; a valid file with nothing usable is an empty `%McEmcomm.Gpx{}`.

## Storing and simplifying routes

`Operations.import_gpx/1` returns `{:ok, %{routes: ..., waypoints: ...}}`, `{:error, :unavailable}` (the storage object cannot be read), or `{:error, :invalid_gpx}`. Neither error touches existing routes.

On success `replace_routes/2` runs one transaction that:

1. Deletes the routes previously read from that attachment (other attachments' routes are kept).
2. Inserts one `OperationRoute` per `trk`/`rte`, with `position` continuing after the operation's existing route count. Names come from the file; a route without a name takes the file's base name, with ` 1`, ` 2`, … appended when the file has several routes. Names are truncated to 255 characters.
3. Runs a single `UPDATE` that sets `length_m = ST_Length(path)` from the path *as uploaded*, and replaces `path` with `ST_Multi(ST_Simplify(path::geometry, 0.00005, true))::geography`. The Douglas-Peucker tolerance is about 5 m, so a one-point-per-second recording shrinks to a few hundred points while its ends and measured length are preserved (the test asserts identical first and last points and `length_m > 30_000`).

`path` is stored as `geography(MultiLineString,4326)`; `OperationRoute` is never cast from user input, only built by `import_gpx/1` and `copy_operation/3`. Operation routes preload ordered by `position`, then `id`.

## Waypoint suggestions

Waypoints are **returned, not saved**. `name_waypoints/1` gives each a usable name: unnamed ones become `Waypoint N`, and repeated names become `Rest Stop`, `Rest Stop (2)` because location names are unique per operation. The file may itself use a name like `Rest Stop (2)`, so a repeat takes the next number that is still free and no two names come back alike. That is what lets the connector choose waypoints by name. After a successful read, the admin page shows a picker (all selected, default geofence radius 500 m, names already used by a location shown disabled). `Operations.import_waypoints/3` then appends the chosen ones as locations after the existing ones, uses the waypoint description as notes, and skips names already in use via `on_conflict: :nothing`, so importing the same file twice adds nothing; the result reports how many were added and how many skipped. Waypoint names are cut to 240 characters before de-duplication. Each location is built through `OperationLocation.changeset/2`, which requires `operation_id`, `name`, and `point`, defaults the geofence radius to 500 m, requires a radius greater than zero, and enforces name uniqueness per operation (error "is already used on this operation"). A changeset error other than that name conflict (for example a zero radius) rolls back the whole import transaction instead of adding some waypoints. Submitted checkbox values are treated as list positions and anything else is ignored. See [Geofencing and sightings](./geofencing-and-sightings.md) for what locations are used for.

Failures are surfaced as flashes: the file stays attached but a message says it could not be read as GPX, or could not be fetched from storage (retry with "Read GPX again").

`Operations.read_waypoints/1` reads the file and returns the same waypoints with the same names, but leaves the attachment's routes alone. It returns the same two errors as `import_gpx/1`.

## Display: members only

- **Member operation page.** `OperationLive.Show` builds `data-routes` with `MapHelpers.routes_json/1`: for each route `{name, color, lines}`, with each line a list of `[lat, lng]` pairs rounded to five decimals (about 1 m). Colors cycle through a six-color palette, and the same pairing drives a text list (`#operation-routes`) showing each route's name and length in miles; a note points to Attachments for the GPX file. The map renders if the operation has locations or routes.
- **Client.** The `LeafletMap` hook parses `data-routes`, draws each as a polyline (weight 4, popup with the route name as a text node, so uploaded names are not parsed as HTML), draws routes before markers so markers sit on top, and includes route points in the fit-to-bounds. See [Maps and client hooks](../architecture/maps-and-client-hooks.md).
- **Not on the public page.** Routes are members-only. `OperationLive.PublicShow` renders only title, window, and description; `public_show_test.exs` imports a GPX into a public operation and asserts the page has no `#operation-routes`, no `[data-routes]`, and none of the route names. An operation with no routes still renders its map with `data-routes='[]'` for members, and no routes section.
- **Download caveat.** Members download the GPX exactly as uploaded, including timestamps and sensor data that the parser ignores. The admin form warns to upload a planned route or cleaned export if that must stay private.

## MCP: `list_op_routes`

`list_op_routes` (title "List operation routes") takes `operation_id` and an optional `cursor`, is read-only, requires the operations OAuth scope and the `:member` role, and returns a page of routes. Each item has `id`, `name`, `length_m`, `position`, and the source `attachment` (`id`, `filename`, `content_type`, `description`); **the line geometry is not sent**. The tool description directs callers to `get_op_attachment_url` to download the file. An invalid or unknown operation id yields a tool error, and an account without an approved membership is refused. See [MCP connector](../integrations/mcp-connector.md).

## MCP: waypoints

Both waypoint tools need the operations scope and the `:admin` role, like the admin page. They find the attachment within the operation, refuse one that is not a GPX file, and read the stored file again with `read_waypoints/1`, so neither redraws routes.

- `list_op_waypoints` returns a page of waypoints, each with `name`, `location`, `description`, and `already_added` (whether the operation already has a location of that name).
- `import_op_waypoints` adds the waypoints given in `names` (1 to 100 per call) with one `geofence_radius_m` (default 500). There is no argument that means all of them. A name the file does not have refuses the whole call; a name the operation already uses is skipped. It returns the `added` and `skipped` counts and all of the operation's locations.

## Tests

- `test/mc_emcomm/gpx_test.exs`: parsing rules above, prefixes/BOM, empty files, rejection of other XML, DTD entity safety.
- `test/mc_emcomm/operations_test.exs`: `import_gpx/1` (naming, simplification, replace-on-reimport, unreadable/non-GPX leaves routes, cascade on attachment delete, repeated waypoint names), `read_waypoints/1` leaving the routes alone, and `copy_operation/3` copying routes.
- `test/mc_emcomm_web/live/operation_live/show_test.exs` and `public_show_test.exs`: member display and public absence.
- `test/mc_emcomm/mcp/tools_test.exs`: `list_op_routes` shape and authorization.
- `test/mc_emcomm/mcp/waypoint_tools_test.exs`: listing, paging, choosing by name, and refusals of the waypoint tools.
