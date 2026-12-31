---
type: concept
title: Net Logger and APRS Check-ins
description: How net sessions, check-ins with location snapshots and tactical call signs, net control, leave/return stints and "nearest to" ranking work in McEmcomm.Net, the PubSub contract (net_session:<id> and nets), the ActiveNet hook, and how the receive-only APRS-IS client, filter builder and packet parser turn position reports into check-ins.
tags: [net-logger, aprs, aprs-is, pubsub, check-ins, net-control, liveview, tactical-call-signs, nearest-stations]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-31T20:05:15.603Z
sources:
  - id: openwiki-source-623d21656e31ebf3d3869697
    resource: repo://config/runtime.exs
  - id: openwiki-source-eabb0c8e9eb519517e5c57a6
    resource: repo://lib/mc_emcomm_web/active_net.ex
  - id: openwiki-source-115ebdcb14c413bd2ee3071c
    resource: repo://lib/mc_emcomm_web/live/net_live/console.ex
  - id: openwiki-source-112ae89c7ab640ca9e77d8c0
    resource: repo://lib/mc_emcomm_web/live/net_live/show.ex
  - id: openwiki-source-0f243c1a2a57ae93a8bc63fe
    resource: repo://lib/mc_emcomm_web/live/operation_live/show.ex
  - id: openwiki-source-8db048b7a0a03f19039a1932
    resource: repo://lib/mc_emcomm/application.ex
  - id: openwiki-source-dcb2d23172e2ad04ac2afd2e
    resource: repo://lib/mc_emcomm/aprs/client.ex
  - id: openwiki-source-8b5485240fcf9534889ea5cd
    resource: repo://lib/mc_emcomm/aprs/filter.ex
  - id: openwiki-source-2233ac1a8d3f46938774380f
    resource: repo://lib/mc_emcomm/aprs/packet.ex
  - id: openwiki-source-2d4871b3fc9ae78c52999792
    resource: repo://lib/mc_emcomm/mcp/tools/nearest_stations.ex
  - id: openwiki-source-68120bc981fe8db39036d319
    resource: repo://lib/mc_emcomm/members.ex
  - id: openwiki-source-f876933f57c8d63be4dc43b4
    resource: repo://lib/mc_emcomm/net.ex
  - id: openwiki-source-052ff78c3ce089c0be2e0a9b
    resource: repo://lib/mc_emcomm/net/net_checkin.ex
  - id: openwiki-source-f7e03958e519528a282273a2
    resource: repo://lib/mc_emcomm/net/net_session.ex
  - id: openwiki-source-e686eefac9f35141f04194ef
    resource: repo://lib/mc_emcomm/tactical_call_sign.ex
  - id: openwiki-source-c445b1cac273290deae40632
    resource: repo://test/mc_emcomm/net_test.exs
  - id: openwiki-source-20e5af8cbe5e70d17cb54a6e
    resource: repo://test/mc_emcomm/state_race_test.exs
generated: { by: "openwiki/0.11.0", at: "2026-12-27T15:13:20.131Z" }
---

# Net Logger and APRS Check-ins

The net logger is the live roster and map for radio nets. `McEmcomm.Net` (`lib/mc_emcomm/net.ex`) is the single context that owns sessions (`NetSession`) and check-ins (`NetCheckin`). It also owns the PubSub contract that keeps LiveViews and the APRS-IS client in sync. A separate, receive-only APRS-IS client feeds position beacons into the same context, so a station can check in over the air as well as by hand.

Related pages: [Operations and RSVPs](operations-and-rsvps.md) (nets attach to an operation in progress), [Tactical call signs and nearest stations](tactical-call-signs-and-nearest-stations.md), [APRS-IS integration](../integrations/aprs-is.md), [MCP connector](../integrations/mcp-connector.md) (tools that call `Net`), and the [net logging and APRS workflow](../workflows/net-logging-and-aprs.md).

## Data model

- **`NetSession`** (`net_sessions`): `name`, `aprs_keyword`, `started_at`, `ended_at`, `notes`. It belongs to `started_by_member`, an optional `net_control_member` and an optional `operation`. A session is "active" while `ended_at` is `nil`. Its `checkins` association is preloaded with `preload_order: [asc: :id]`, so `get_session!/1` and `get_session/1` return the roster in the order check-ins were made regardless of where the rows are physically stored.
- **`NetCheckin`** (`net_checkins`): `call_sign`, an optional `tactical_call_sign`, `member_id` (auto-matched), a location snapshot (`location_name`, `location_point` as PostGIS geometry), `notes`, `recorded_at`, `ended_at`, an `idempotency_key` (1 to 128 characters), and `aprs_call_sign`. `NetCheckin.display_name/1` returns the tactical call sign when present, otherwise the call sign.
- `aprs_call_sign` holds the full station id with SSID (for example `K4GWA-4`). It is set only by APRS reports and is never cast from user input.
- The keyword is trimmed, 2 to 32 characters, with no whitespace. A partial unique index (`net_sessions_active_aprs_keyword_index`) keeps it unique among active nets.

## Session lifecycle

- **Start.** `start_session/2` accepts only an `:approved` member, and checks again in the transaction (`as_approved/2`), so a member deactivated while the console was open gets `{:error, :not_approved}`. It defaults the name to the start date and requires the operation, if any, to be in progress (`Operations.active_id?/1`). The starter becomes the initial net control, and if they have a call sign they are logged as the first check-in (through `check_in/2`, so the planned tactical call sign applies). The function then broadcasts `{:nets_changed, :session_started}`.
- **End.** `end_session/1` runs in a transaction that sets `ended_at` and closes every still-open check-in at the same instant, so no check-in outlives its net. It then broadcasts `{:session_ended, session}` on the net topic and `{:nets_changed, :session_ended}`. Ending a net that has already ended returns `{:error, :ended}`. The same refusal guards every other write to a session: `update_aprs_keyword/2`, `check_in/2`, `assign_net_control/2`, `vacate_net_control/1` and `assign_operation/2` all work from the net's own row, locked `FOR UPDATE`, rather than from the caller's struct (`on_air/2`). A LiveView holding a stale session cannot write to an ended net, and nothing can join a net while it is being ended. Broadcasts go out after the commit.
- **Rename and keyword.** `rename_session/2` broadcasts `:session_renamed`. `update_aprs_keyword/2` broadcasts `:session_updated` and `{:nets_changed, :keyword}`.
- **Operation assignment.** `assign_operation/2` accepts `nil` to clear the assignment. A non-nil id must pass the same in-progress validation, and the change notifies `:operation`. After a successful assignment, open check-ins of members covered by the operation's tactical plan that have no tactical call sign yet take the planned one (unless another station already holds it). In the UI, an operation that is already assigned stays selectable even if it has since ended (`assignable_operations/1` in `NetLive.Show`).

## Check-ins, location snapshots and stints

`check_in/2` normalizes the call sign (trim and upcase), matches a `Member` by call sign, stamps `recorded_at`, resolves a tactical call sign and a location snapshot, and broadcasts `{:checkin_added, checkin}`.

The location is chosen by a `location_ref` that the client sends but the server resolves:

| `location_ref` | Resolved snapshot |
| --- | --- |
| blank, absent or `qth` | The matched member's QTH, named "QTH" (empty if no member or no QTH) |
| `default:ID` | A `DefaultLocation` |
| `op:ID` | An `OperationLocation`, only if it belongs to the session's operation |
| `none`, or any unknown or foreign id | No location |

**Stints.** An operator who leaves and returns checks in again. Each stint is its own row, so the log keeps every join and leave with its duration (`NetCheckin.duration_seconds/1` is `nil` while open). `check_out/2` sets `ended_at` and broadcasts `:checkin_updated`. If the operator was net control, the role becomes vacant. A check-in that is already closed, by the net ending or by somebody else, is returned with the end it has and broadcasts nothing.

**Idempotency.** An optional `"idempotency_key"` makes retries safe (used by MCP check-ins). With the net's row locked, `check_in/2` first looks for a check-in with that key on the net, returns it if there is one, and broadcasts nothing. The unique index `net_checkins_idempotency_key_index` backs this up. The context still answers a repeated key after the net has ended with the recorded row rather than `{:error, :ended}`. The MCP `add_checkin` tool checks that the net is on the air before it calls `check_in/2`, so an MCP retry after the end gets the "ended" message instead.

**Corrections.** `update_checkin/3` is allowed after the net has ended, and can change only the call sign, tactical call sign and notes through the changeset. It re-matches the member when the call sign changes. A new call sign on a named check-in that is still on the air is refused when it would leave two stations on the air with one tactical call sign; a check-in that has left may be corrected freely. It re-resolves the location only when `location_ref` is non-blank. Otherwise the existing snapshot is kept. The edit notifies `{:nets_changed, :checkin}`.

## Net control

`assign_net_control/2` requires an approved member (otherwise `{:error, :not_approved}`). `vacate_net_control/1` clears the role. The id is set programmatically and never cast from user input. Both broadcast `:session_updated` with a freshly reloaded session. When a member stops being approved, `Members.transition_status/4` calls `release_net_control/1`, which vacates every net on the air they control; ended nets keep their last operator on record. The show page offers "Take net control", a call-sign search modal and "Vacate".

## Tactical call signs

A tactical call sign (for example `SAG1`) is the name a station goes by on the net instead of its own call sign. `McEmcomm.TacticalCallSign` normalizes it (trim, collapse inner whitespace, blank becomes `nil`) and caps it at 32 characters. Rules in `McEmcomm.Net`:

- **Uniqueness among stations on the air.** A tactical call sign may be held by only one call sign at a time among a net's open check-ins; a clash is refused with the changeset error "is already in use on this net by <holder>". The same call sign may hold it on several open rows. The comparison is case-insensitive, and a name is free again once its holder leaves.
- **Resolution on `check_in/2`.** An explicit value wins. Otherwise the station inherits the name from its last stint on this net, or else the one the net's operation plans for the matched member (`Operations.planned_tactical_call_sign/2`). An inherited name that another station has since taken is silently dropped, not refused. APRS-inserted check-ins resolve the same way.
- **Renaming.** `update_checkin/3` renames or (when blank) clears the name. The same uniqueness rule is checked when it only corrects the call sign of a named, open check-in; the refusal appears on the tactical call sign field and nothing is changed. `set_tactical_call_sign/3` does the same for the open check-in under a call sign and returns `{:error, :not_on_net}` when there is none.
- **Plan back-fill.** See operation assignment above.

## Nearest to

`Net.nearest_stations/3` ranks stations on the air by straight-line distance from a point.

- It takes one net or a list, and a limit (default 10). Only open check-ins with a position are ranked, using PostGIS `ST_Distance` on geography (meters), ties broken by call sign.
- A call sign with several open check-ins counts once, at its most recent. It returns `%{stations: [%{checkin, distance_m}], unlocated_count: n}`, where `unlocated_count` is the number of stations on the air with no position. An ended net has no open check-ins, so it has no nearest stations.
- `Net.nearest_target/2` resolves a place from the same refs as check-in locations (`default:ID`, or `op:ID` of the net's own operation). Anything else, including `qth`, blank or another operation's location, is `:error`. `list_active_sessions_for_operation/1` lists nets on the air for an operation, newest first.
- `Net.nearest_for_operation/3` takes that list and makes the choice shared by the operation page and the MCP nearest-stations tool: it ranks the nets' stations with `nearest_stations/3`, or, only when the list is empty, members by home location (`Members.nearest_members/2`). The key present in the result, `stations` or `members`, tells which. A net with no ranked stations does not trigger the fallback, and the net page never uses it.

See [Tactical call signs and nearest stations](tactical-call-signs-and-nearest-stations.md) for the ranking detail.

## PubSub contract

Both topics go over `McEmcomm.PubSub`.

| Topic | Subscribe | Messages |
| --- | --- | --- |
| `net_session:<id>` | `Net.subscribe/1` (`Net.topic/1` builds the name) | `{:checkin_added, checkin}`, `{:checkin_updated, checkin}`, `{:session_updated, session}`, `{:session_renamed, session}`, `{:session_ended, session}` |
| `nets` | `Net.subscribe_nets/0` | `{:nets_changed, reason}` with reason `:session_started`, `:session_ended`, `:keyword`, `:operation`, `:checkin` or `:aprs_checkin` |

- Check-in payloads are preloaded with `:member`. `{:session_updated, _}` carries a session reloaded through `get_session!/1` (control member, operation locations, check-ins).
- `nets` signals changes to the inputs of the APRS-IS filter: active nets, their keywords or operations, and their open check-ins. It carries no data. Consumers re-query.
- Failed writes broadcast nothing (`notify_nets_changed/2` passes errors through).
- **Consumers.**
  - `NetLive.Show` subscribes to `net_session:<id>` on connected mount. It appends or replaces check-ins, reloads on `:session_ended`, and recomputes map markers.
  - `McEmcomm.Aprs.Client` subscribes to `nets`.
  - `McEmcommWeb.ActiveNet` also subscribes to `nets`. It is an `on_mount` hook in every `live_session` that keeps `@active_net` (`latest_active_session/0`) fresh for the header emblem. It re-queries only on `:session_started` and `:session_ended`, and it halts every `{:nets_changed, _}` message. A LiveView that needs those messages must attach its own hook before it with `ActiveNet.attach_before/3`, which must return `{:cont, socket}` for them so `@active_net` stays current.

## APRS-IS check-ins

```mermaid
flowchart TD
    A["APRS-IS server line"] --> B["Client handle_line"]
    B -->|"starts with #"| C["Logged only"]
    B --> D["Packet.position_report"]
    D -->|"not a position or out of range"| E["error, dropped"]
    D -->|"ok: station, call_sign, point, comment"| F["Net.record_aprs_position"]
    F --> G["For each active net: keyword in comment?"]
    G --> H["Transaction with FOR UPDATE lock on session"]
    H -->|"tracked station"| I["moved: update pin"]
    H -->|"open check-in and keyword"| J["tracked: hand tracking to this station"]
    H -->|"no open check-in and keyword"| K["inserted: new check-in"]
    H -->|"otherwise or net ended"| L["rolled back, ignored"]
    I --> M["broadcast checkin_updated"]
    J --> M
    K --> N["broadcast checkin_added"]
    J --> O["nets_changed aprs_checkin"]
    K --> O
    O --> P["Client rebuilds filter"]
```

Caption: an APRS-IS line becomes a parsed position, then `Net.record_aprs_position/1` decides per active net whether it moves, tracks, inserts or ignores.

### Packet parsing (`McEmcomm.Aprs.Packet`)

- It is the only module that reads raw lines (through the `aprs` package). `position_report/1` returns `{:ok, %{station, call_sign, ssid, point, comment}}` or `:error`. A parser crash is rescued and treated as `:error`.
- It accepts only the position data types: plain, with message, timestamped, timestamped with message, and both Mic-E encodings. Status, message, object, item, telemetry and weather packets are deliberately not check-ins.
- Only the line ending is stripped before parsing, because a compressed position may end in meaningful spaces. Trailing whitespace is trimmed from the comment instead.
- Latitude must be within ±90 and longitude within ±180. The point is built as `Geo.Point` with `srid: 4326` in lng/lat order.
- `call_sign` is the upcased base call, which is what members are matched on. `station` appends `-SSID` when the SSID is not nil, `""` or `"0"`. A missing comment becomes `""`.

### Position semantics (`Net.record_aprs_position/1`)

The comment is lowercased and checked for each active net's keyword as a case-insensitive substring. Each net is handled independently in a transaction that locks the session row (`FOR UPDATE`) and requires `ended_at` to be `nil`. The outcome is chosen from the open check-in for the base call sign:

1. **Already tracked station** (`aprs_call_sign` equals the sending station): the pin moves, with or without the keyword (`:moved`).
2. **Open check-in and keyword** (manual check-in, or another SSID of the operator): tracking is handed to this exact station and the pin moves (`:tracked`).
3. **No open check-in and keyword**: a new check-in is inserted, with the location named "APRS", the member auto-matched, a tactical call sign resolved as for manual check-ins, and `aprs_call_sign` set (`:inserted`).
4. Otherwise nothing happens. Beacons from the operator's other SSIDs, such as a home station, are ignored unless they send the keyword. A net that ended mid-flight rolls back and is never revived.

`:inserted` and `:moved` produce `{:checkin_added, _}` and `{:checkin_updated, _}` respectively on the net topic. `:tracked` produces `{:checkin_updated, _}`. `:inserted` and `:tracked` also send `{:nets_changed, :aprs_checkin}`, because the tracked-station set changed. Plain moves do not. The row lock makes processing idempotent when the same report arrives more than once (a late digipeated copy, a beacon repeated unchanged) or races `end_session/1`: a repeat only rewrites the point already recorded and never revives an ended net. Tracking ends when the operator leaves or the net ends, since `aprs_filter_inputs/0` only lists stations from open check-ins in active nets.

### Filter inputs and builder

`Net.aprs_filter_inputs/0` returns `{points, stations}`. Both lists are empty when no net is active. Otherwise `points` is every default location plus the locations of each active net's operation, and `stations` is the distinct `aprs_call_sign` values of open check-ins in active nets (SSID kept).

`McEmcomm.Aprs.Filter` is pure:

- `build/3` returns `""` when there are no points. Otherwise it returns terms joined by spaces (the server ORs them): `r/lat/lon/km` for each unique point (rounded to 3 decimals, sorted) plus `b/CALL-SSID` budlist terms (uppercased, validated against `[A-Z0-9-]+`, deduplicated). It logs a warning past 400 bytes because aprsc and javAPRSSrvr may truncate the line.
- `login_line/4` produces `user CALL pass PASS vers mc_emcomm VERSION filter F`. `filter_line/1` produces `#filter F`.

### The client (`McEmcomm.Aprs.Client`)

A single GenServer started by `McEmcomm.Application` serves every active net. It is skipped when `:start_aprs_client` is false, which is the test setting. Client tests start their own instance against a fake server.

- **Filter refresh.** On start, on `{:nets_changed, _}` (debounced 500 ms), and every 60 s as a safety net, it rebuilds the filter through `Net.aprs_filter_inputs/0`. Database errors are logged and swallowed, so the next refresh retries and the supervisor does not crash-loop.
- **Connection.**
  - An empty filter closes the socket and idles disconnected.
  - A changed filter on an open connection is pushed in-band with `#filter` rather than reconnecting.
  - An unchanged filter while idle triggers a connect.
- **Failure handling.** Close, socket error, send failure or 120 s without traffic triggers a reconnect with exponential backoff, from 1 s up to 60 s. The backoff resets on a successful connect.
- **Inbound lines.** Lines starting with `#` are server comments, logged only (`# logresp` at info level). Other lines go through `Packet.position_report/1` into `Net.record_aprs_position/1`. Exceptions per line are logged and do not kill the client.
- **Receive-only.** The default passcode is `-1`, so the client never transmits. The login call sign only identifies the client to the server.
- **Diagnostics.** `Client.state/1` returns `%{status: :idle | :connecting | :connected, filter: ...}`.

### Configuration

`config :mc_emcomm, :aprs` in `config/runtime.exs`. Each key can also be overridden per instance through `Client.start_link/1` options.

| Key | Environment variable | Default |
| --- | --- | --- |
| `server` | `MC_EMCOMM_APRS_SERVER` | `rotate.aprs2.net` |
| `port` | `MC_EMCOMM_APRS_PORT` | `14580` |
| `call_sign` | `MC_EMCOMM_APRS_CALLSIGN` | `WB2EOC` |
| `passcode` | `MC_EMCOMM_APRS_PASSCODE` | `-1` |
| `radius_km` | `MC_EMCOMM_APRS_RADIUS_KM` | `25` |

## LiveViews

- **`NetLive.Console`** (`/app/net`) lists active and past nets and starts a session. The form takes a name (defaulting to the operator's local date, using the browser's `tz_offset_minutes` connect param), a required APRS keyword and an optional operation among those in progress. Non-approved members get a flash error. Changeset errors, such as a duplicate keyword, re-render the form.
- **`NetLive.Show`** (`/app/net/:id`) is the live roster and map. It supports rename, keyword and operation editing, net control, check-in with an optional tactical call sign and a location choice, edit and "Leave", and ending the net. The roster shows the tactical call sign ahead of the call sign, an "APRS · station" badge for APRS-tracked rows, and the join, leave and duration for each stint. While the net is live, a check-in that matches no member shows who holds its call sign in license records, looked up after the page has the check-in (see [Call-Sign License Lookup](../integrations/call-sign-lookup.md)); an ended net looks nothing up. Also while live, a "Nearest to" section lets the user pick a catalog location, an operation location or a point on a map and lists the nearest stations; the ranking is recomputed with the markers on every check-in, APRS position or operation change, and a place that no longer resolves clears the choice. It is hidden once the net ends. While a net is live, the map shows only open check-ins. After the net ends, it shows everyone who checked in with a location. Markers are de-duplicated by call sign and coordinates. Ids sent by the client go through `ParamHelpers.id/1`: a malformed id or a check-in not on this roster leaves edit and Leave doing nothing, and an operation or member that cannot be found is refused with a flash.

Other entry points call the same context. The MCP connector covers what the net page does, for any approved member:

| MCP tool | Context function |
| --- | --- |
| `list_active_nets`, `list_past_nets` | `list_active_sessions/0`, `list_past_sessions/0` (newest first, ties by id) |
| `start_net`, `end_net`, `rename_net` | `start_session/2`, `end_session/1`, `rename_session/2` |
| `set_net_aprs_keyword`, `set_net_operation` | `update_aprs_keyword/2`, `assign_operation/2` |
| `add_checkin`, `edit_checkin`, `check_out_station` | `check_in/2` (with idempotency keys), `update_checkin/3`, `check_out/2` |
| `set_net_tactical_call_sign` | `set_tactical_call_sign/3` |
| `assign_net_control`, `vacate_net_control` | `assign_net_control/2`, `vacate_net_control/1` |
| `list_net_checkins` | `get_session/1`, which returns `nil` for an unknown id instead of raising |

## Tests

`test/mc_emcomm/net_test.exs` covers roster ordering (check-ins listed in the order made, even after a row is rewritten), location snapshots, net control, operation assignment, nearest-station ranking and tactical call sign rules (uniqueness regardless of case, release on leave, inheritance, planned names). `test/mc_emcomm/net_aprs_test.exs` covers APRS semantics, filter inputs and keyword rules. `test/mc_emcomm/aprs/packet_test.exs` pins what is read from real packet forms. `state_race_test.exs` runs two requests at once: a check-in against the end of a net, two ends, and two stations taking one tactical call sign. `test/mc_emcomm/aprs/client_test.exs` runs the client against a fake server. LiveView tests are under `test/mc_emcomm_web/live/net_live`.

## Safe-change notes

- A new write that depends on the net being on the air goes through `on_air/2`, and uses the row it is given. When it also depends on a member being approved, take `as_approved/2` first: `Members.transition_status/4` locks the member before the net, and the opposite order can deadlock.

- Any new change that affects the APRS filter inputs must call `notify_nets_changed/2` or `broadcast_nets_changed/1`. Otherwise the client only learns of it at the next 60 s refresh.
- Keep `aprs_call_sign` and the net control id uncast from user input.
- Swap parsers inside `Packet` only. `Net` depends only on its position map.
