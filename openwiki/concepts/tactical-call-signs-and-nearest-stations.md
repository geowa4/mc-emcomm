---
type: concept
title: Tactical call signs and nearest stations
description: How tactical call signs (names such as SAG1) are assigned to stations on nets and planned per member on operations, and how the "nearest to" ranking of stations by distance works on the net page, the operation page, and the nearest_stations MCP tool (by net or by operation, with a home-location fallback), including the ActiveNet.attach_before/3 hook ordering the operation page depends on.
tags: [tactical-call-signs, nearest-stations, nets, operations, mcp, liveview, postgis]
verified:
  - by: openwiki/0.11.0
    at: 2026-12-27T15:13:20.131Z
sources:
  - id: openwiki-source-eabb0c8e9eb519517e5c57a6
    resource: repo://lib/mc_emcomm_web/active_net.ex
  - id: openwiki-source-073a7eefa800428e6a03ce46
    resource: repo://lib/mc_emcomm_web/components/map_components.ex
  - id: openwiki-source-112ae89c7ab640ca9e77d8c0
    resource: repo://lib/mc_emcomm_web/live/net_live/show.ex
  - id: openwiki-source-0f243c1a2a57ae93a8bc63fe
    resource: repo://lib/mc_emcomm_web/live/operation_live/show.ex
  - id: openwiki-source-2d4871b3fc9ae78c52999792
    resource: repo://lib/mc_emcomm/mcp/tools/nearest_stations.ex
  - id: openwiki-source-26b458bc869f82c919ba30be
    resource: repo://lib/mc_emcomm/mcp/tools/present.ex
  - id: openwiki-source-38cb76ab9fa769fca68c9f56
    resource: repo://lib/mc_emcomm/mcp/tools/set_net_tactical_call_sign.ex
  - id: openwiki-source-44112fc7b697524c2a050bd9
    resource: repo://lib/mc_emcomm/mcp/tools/set_op_tactical_call_sign.ex
  - id: openwiki-source-68120bc981fe8db39036d319
    resource: repo://lib/mc_emcomm/members.ex
  - id: openwiki-source-f876933f57c8d63be4dc43b4
    resource: repo://lib/mc_emcomm/net.ex
  - id: openwiki-source-052ff78c3ce089c0be2e0a9b
    resource: repo://lib/mc_emcomm/net/net_checkin.ex
  - id: openwiki-source-44a1ee6ac714bb94da35c5b8
    resource: repo://lib/mc_emcomm/operations.ex
  - id: openwiki-source-8d0e7f872e28b07c8d70994c
    resource: repo://lib/mc_emcomm/operations/operation_tactical_call_sign.ex
  - id: openwiki-source-e686eefac9f35141f04194ef
    resource: repo://lib/mc_emcomm/tactical_call_sign.ex
  - id: openwiki-source-576ccf87137431d982546b3e
    resource: repo://priv/repo/migrations/20260831000000_create_initial_schema.exs
  - id: openwiki-source-4bfe8defae8b996894b5322f
    resource: repo://test/mc_emcomm/mcp/tools_test.exs
  - id: openwiki-source-c445b1cac273290deae40632
    resource: repo://test/mc_emcomm/net_test.exs
  - id: openwiki-source-20e5af8cbe5e70d17cb54a6e
    resource: repo://test/mc_emcomm/state_race_test.exs
generated: { by: "openwiki/0.11.0", at: "2026-12-27T15:13:20.131Z" }
---

# Tactical call signs and nearest stations

Two related features were added to the net logger and the operations pages (SPEC.md §32 and §33):

- **Tactical call signs**: a free-text name such as `SAG1` or `Rest Stop 2` that a station goes by for the length of a net, instead of the operator's own call sign. A name can also be *planned* for a member on an operation before any net exists.
- **Nearest stations**: a ranking of stations by straight-line distance from a chosen place. It is shown on the net page and the operation page, and the `nearest_stations` MCP tool returns it. For an operation with no net on the air, members are ranked by home location instead.

They are documented together because the ranking is where the tactical name matters most: wherever a station is named, the tactical call sign leads and the real call sign follows. Background lives in [Net logger](net-logger.md), [Operations and RSVPs](operations-and-rsvps.md), [Net logging and APRS](../workflows/net-logging-and-aprs.md) and the [MCP connector](../integrations/mcp-connector.md).

## Tactical call signs

### Shape and normalization

`McEmcomm.TacticalCallSign` holds the rules shared by `Net` and `Operations`:

- `normalize/1` trims, collapses inner whitespace to single spaces, and turns a blank into `nil`. Case is kept as typed.
- `same?/2` compares two names case-insensitively.
- `validate/2` applies `normalize/1` to a changeset field and caps it at 32 characters (`max_length/0`, also used for the MCP input schemas).

The database column is `citext`, so uniqueness checks are case-insensitive. The baseline migration `20260831000000_create_initial_schema` creates the nullable `net_checkins.tactical_call_sign` column and the `operation_tactical_call_signs` table.

### Two places a name lives

| Where | Schema | Meaning |
| --- | --- | --- |
| `net_checkins.tactical_call_sign` | `McEmcomm.Net.NetCheckin` | The live name of a station on one net. Like the location, it is a per-check-in snapshot. |
| `operation_tactical_call_signs` | `McEmcomm.Operations.OperationTacticalCallSign` | The plan: one name per member per operation. |

The plan table has two unique indexes. `(operation_id, member_id)` gives a member one name per operation. `(operation_id, tactical_call_sign)` is `operation_tactical_call_signs_sign_index` and reports "is already assigned on this operation", so a name belongs to one member per operation regardless of case. The changeset casts only the name. The context sets `operation_id` and `member_id`.

`NetCheckin.display_name/1` returns the tactical call sign when present and the call sign otherwise. The net page's `station_label/1` builds `"SAG1 (K4ABC)"` for map markers.

### How a name gets onto a check-in

`Net.check_in/2` resolves the name in this order:

1. An explicit `"tactical_call_sign"` in the attrs, normalized.
2. Otherwise `inherited_tactical_call_sign/3`. This uses the name from the same call sign's most recent stint on this net, or else the name planned for the matched member on the net's operation (`Operations.planned_tactical_call_sign/2`).
3. An inherited name is silently dropped if another station on the air has since taken it. An explicit name that collides is refused.

APRS-created check-ins (`insert_aprs_checkin/4` in `Net`) take the inherited or planned name the same way, because a station that joins by beacon has nobody typing a name.

`Net.update_checkin/3` (the roster edit modal) renames a station, or clears the name when blank, and `Net.set_tactical_call_sign/3` is a by-call-sign wrapper around it. The wrapper finds the station's open check-in, returns `{:error, :not_on_net}` if there is none, and otherwise calls `update_checkin/3`. Updates broadcast `{:checkin_updated, _}` on the net topic and `{:nets_changed, :checkin}` on the global topic.

When a net is assigned to an operation (`Net.assign_operation/2`), `apply_planned_tactical_call_signs/1` runs after the update. It names every open check-in that has a matched member covered by the plan and no tactical call sign yet, oldest first, skipping a name already held by another station.

### Uniqueness invariant

A tactical call sign names one station on the air at a time. At check-in, `validate_tactical_call_sign_free/1` queries open check-ins (`ended_at` is null) of the same net with the same name and a *different* call sign. For a correction, `validate_correction_keeps_name_unique/2` makes the same query, leaving out the check-in being corrected and judging the row as it will be stored. The check and the write happen under a lock on the net's row, so two stations cannot take one name at the same moment. If one exists, the changeset error is "is already in use on this net by <holder>". Consequences:

- The same call sign may hold the name on several open check-ins.
- A name is free again once its holder leaves (`check_out/2`).
- The rule is enforced in application code, with no database index for it. The plan table, by contrast, has a real unique index.
- A correction is checked when it changes the name, and when it changes the call sign of a named check-in still on the air. The error is on the tactical call sign field and nothing is changed; renaming or clearing the name in the same edit is accepted.
- A check-in that has left the net may have its call sign corrected freely.

Changing the operation's plan does not rename stations already on the air. `Operations.set_tactical_call_sign/3` only affects later check-ins and later assignments of the net.

### Planning on an operation

`Operations.set_tactical_call_sign/3` upserts on `(operation_id, member_id)`, replacing the member's previous name. A blank name deletes the row and returns `{:ok, nil}`. `list_tactical_call_signs/1` returns the plan ordered by name. `tactical_call_signs_by_member/1` returns it as a `%{member_id => name}` map for backfilling. The admin operation edit page (`#tactical-form`, `#tactical-call-signs`, `set_tactical`/`remove_tactical` events) is the UI for it. The member operation page shows the plan and uses it to name members in the home-location fallback list.

## Nearest stations

### The ranking function

`Net.nearest_stations(sessions, point, limit \\ 10)` takes one net or a list of nets and a `Geo.Point`:

1. Take the **open** check-ins of those nets (`ended_at` is null). A call sign with more than one open check-in counts once, at its most recent one (`DISTINCT` by call sign, ordered by `recorded_at` then `id` descending).
2. Rank those that have a `location_point` by `ST_Distance` on geography, in meters, nearest first. Ties break by call sign. The result is limited to `limit`.
3. Count the open check-ins with no position separately as `unlocated_count`.
4. Preload each ranked check-in's `:member`.

It returns `%{stations: [%{checkin:, distance_m:}], unlocated_count:}`. An empty session list, or an ended net, yields no stations and a zero count.

The position of a station is the check-in's `location_point`. It is a snapshot. It can come from the matched member's QTH (named "QTH"), a catalog or operation location chosen at check-in, or an APRS position report, which sets `location_name` to "APRS". When APRS tracks a station, `NetCheckin.aprs_position_changeset/3` moves the pin, so the ranking follows it. In practice this means "active net check-ins/APRS positions", with member QTH only entering through the check-in's snapshot.

### The shared choice for an operation

`Net.nearest_for_operation(sessions, point, limit \\ 10)` decides who is ranked for an operation. The operation page and the MCP tool's `operation_id` mode both call it, so they follow one rule. Callers pass the operation's nets on the air, from `Net.list_active_sessions_for_operation/1`:

- **At least one net**: `Net.nearest_stations/3` across all of them. The result has a `stations` key.
- **No net**: `Members.nearest_members/2`, the home-location fallback. The result has a `members` key.

The key present tells the caller which ranking it got. The fallback depends only on there being no net: a net on the air with no located stations gives an empty `stations` list, never home locations.

`Members.nearest_members/2` ranks approved members with a `qth_point` by `ST_Distance`, ties by name then id, limited to 10 by default. It loads only `id`, `name`, `call_sign` and `qth_point`, and counts approved members without a QTH as `unlocated_count`.

### Targets

`Net.nearest_target(session, ref)` resolves a place from the same client refs a check-in location uses:

- `"default:<id>"` is a catalog (default) location.
- `"op:<id>"` is a location of the operation the net is assigned to. A location of another operation, a blank ref, `"qth"`, or anything unrecognized is `:error`.

The net page and the MCP tool's `net_id` mode also accept a bare point. For an operation, on the page and in the tool's `operation_id` mode, the target is always one of that operation's own locations.

### Net page

The `#nearest-to` section of `NetLive.Show` appears only while the net is live. Its select offers the assigned operation's locations, the catalog locations, and "Point on map…". The point picked on the map belongs to that viewer's page and is never saved or broadcast.

`assign_nearest/1` is called from `assign_markers/1`, so the ranking is recomputed whenever the page handles `{:checkin_added, _}`, `{:checkin_updated, _}`, `{:session_updated, _}` or `{:session_ended, _}`, and on target changes. A station that checks in, leaves or moves over APRS is re-ranked without a reload. An ended net, or a target that stops resolving (for example its operation was unassigned), clears the choice. The chosen place is added as a marker on the net map. The net page has no home-location fallback.

### Operation page and the home-location fallback

`OperationLive.Show` has a "Nearest stations" button per location, one open at a time (pressing it again closes it). `assign_nearest/1` calls `Net.nearest_for_operation(nets, location.point)` with the page's current nets, so it shows at most 10 stations or, with no net on the air, at most 10 members. The fallback is computed when a location is chosen or when the set of nets changes. It does not react to members editing their profiles.

`MapComponents.nearest_stations/1` renders both shapes as an ordered list in an `aria-live="polite"` region that exists before anything is chosen, so a later answer is announced. A station with a tactical call sign shows it first (`#nearest-station-tactical-<id>`), then the call sign, member name and location label. The fallback list names members by the operation's plan map (`#nearest-member-tactical-<id>`).

### Keeping the operation page live: `ActiveNet.attach_before/3`

`McEmcommWeb.ActiveNet` is an `on_mount` hook in every `live_session`. It subscribes to the global `nets` topic and keeps `@active_net` (the latest net on the air) current for the header emblem. Its `:handle_info` hook, registered under the name `:active_net`, **halts** every `{:nets_changed, _}` message. For `:session_started` and `:session_ended` it first re-queries `@active_net`. For every other reason (`:keyword`, `:operation`, `:checkin`, `:aprs_checkin`) it just drops the message.

Hooks run in the order they were attached, and `{:halt, socket}` stops the chain. So a LiveView that attaches a plain hook after `ActiveNet.on_mount/4` never sees `{:nets_changed, _}`. The operation page needs those messages to know that a net started, ended or was assigned to its operation. `attach_before(socket, name, fun)` solves this by:

1. detaching the `:active_net` hook,
2. attaching `fun` under `name`,
3. re-attaching the `ActiveNet` hook behind it.

```mermaid
sequenceDiagram
    participant Net as Net context
    participant LV as OperationLive.Show
    participant Own as hook operation_nets
    participant AN as hook active_net
    Net->>LV: nets_changed with a reason
    LV->>Own: handle_info runs first
    Own-->>LV: cont, nets refreshed for some reasons
    LV->>AN: handle_info runs next
    AN-->>LV: halt, active_net assign updated only for start or end
```

The caption: a `{:nets_changed, reason}` message reaches the operation page's own hook before the ActiveNet hook, which then halts it.

Rules this imposes:

- `fun` must return `{:cont, socket}` for `{:nets_changed, _}`, or `@active_net` goes stale. The operation page's `handle_nets_changed/2` always returns `{:cont, ...}`.
- Because the order is "own hook, then ActiveNet", on `:session_started` and `:session_ended` the operation page's `fun` runs **before** `@active_net` is re-assigned. Do not read `@active_net` from inside such a hook, and rely on `Net` queries instead.
- It must be called from `mount/3`, after `ActiveNet.on_mount/4` has attached its hook. The operation page does `ActiveNet.attach_before(:operation_nets, &handle_nets_changed/2)` in `mount/3`.

The operation page reacts only to `:session_started`, `:session_ended` and `:operation`. It then calls `assign_nets/1`, which re-lists `Net.list_active_sessions_for_operation/1`. If the list of ids changed, it unsubscribes from nets that left and subscribes to the per-net topic of new ones (when connected), then recomputes the ranking. Check-in events on those per-net topics (`:checkin_added`, `:checkin_updated`) also recompute it. `{:session_ended, _}`, `{:session_updated, _}` and `{:session_renamed, _}` are accepted and ignored, so a renamed net keeps its old name in the `#nearest-nets` caption, and a name given by re-saving an unchanged assignment reaches the list at the next check-in event.

Only this page currently uses `attach_before/3`. The net page subscribes to its own net topic directly and does not need the global topic.

## MCP tools

These tools are registered with the MCP connector (see [MCP connector](../integrations/mcp-connector.md)).

| Tool | Access | Behavior |
| --- | --- | --- |
| `nearest_stations` (read-only) | `member` scope, `:member` role | Ranks who is nearest a place, for exactly one of `net_id` or `operation_id`. `limit` is 1 to 50, default 10. The two modes and the result are described below the table. |
| `set_net_tactical_call_sign` (idempotent write) | `member` scope, approved profile | `net_id`, the station's own `call_sign`, and `tactical_call_sign` (null clears). Calls `Net.set_tactical_call_sign/3`. Refused for an ended net, for a call sign with no open check-in, and when another station holds the name. |
| `edit_checkin` (idempotent write) | `member` scope, approved profile | Corrects one check-in by id, on the air or after the net has ended, through `Net.update_checkin/3`. `tactical_call_sign` is one of its fields (null clears), next to the call sign, notes and location. |
| `set_op_tactical_call_sign` (idempotent write) | `operations` scope, `:admin` role | `operation_id`, `member_id` and a name (null removes). Only an approved member may be given a name, but removal is always allowed. Returns the operation's whole plan, which `get_op` also carries as `tactical_call_signs`. |

`add_checkin` also accepts an optional `tactical_call_sign`.

### `nearest_stations`: modes and result

Giving neither or both of `net_id` and `operation_id` is refused.

| | `net_id` | `operation_id` |
| --- | --- | --- |
| Place | Exactly one of `location_id` (a location of the operation the net is assigned to), `default_location_id` or `point` | `location_id` only, a location of that operation |
| Ranking | `Net.nearest_target/2` for a named place and `Net.nearest_stations/3`, as on the net page | `Net.nearest_for_operation/3`, as on the operation page |
| Nothing on the air | An ended net is refused | Falls back to approved members by home location |

Both modes return the same fields:

- `ranked_by`: `stations_on_air` or `home_locations`. It says which list holds the answer; the other is empty.
- `net`: the net asked for, null with `operation_id`. `nets` lists every net whose stations are ranked, and is empty for the fallback.
- `target`: the place's `name` (null for a bare point) and `location`.
- `stations`: check-ins, nearest first, each with its live `tactical_call_sign`.
- `members`: members by home location, nearest first. Each has only `id`, `name`, `call_sign`, `tactical_call_sign` and the distances, not the home coordinates. The tactical name here is the one the operation *plans* for the member, null when there is none.
- `unlocated_count`: stations on the air with no position or, for `home_locations`, approved members with no home location.

`Present` gives every ranked row `distance_m` rounded to 0.1 m and `distance_mi` rounded to 0.1 mi. The tool description tells the assistant to check `ranked_by`, to say when the answer is home locations and not where members are now, and to lead with the tactical name.

## Testing

- `test/mc_emcomm/net_test.exs`: ranking order and units, limit and tie-break, left stations and unlocated counts, de-duplication by call sign, multi-net ranking, `nearest_target/2`, and the "tactical call signs" group (refusal while another holds a name, case-insensitive clash, freed on leaving, carry-over and drop on a taken name, plan at check-in, assignment backfill, APRS check-in, call sign corrections).
- `test/mc_emcomm/operations_test.exs`: planning, replacing, removing, case-insensitive uniqueness and the length bound.
- `test/mc_emcomm/mcp/tools_test.exs`: `nearest_stations` ranking and refusals in both modes, the home-location fallback with planned names, ranking across an operation's nets, and the naming and planning tools.
- `test/mc_emcomm/members_test.exs`: the home-location ranking.
- LiveView tests (`net_live/show_test.exs`, `operation_live/show_test.exs`, `admin_live/operation_index_test.exs`) cover the DOM ids these pages expose. `state_race_test.exs` has two stations asking for one name at once. `active_net_test.exs` does not exercise `attach_before/3` directly.
