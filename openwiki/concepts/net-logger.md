---
type: concept
title: Net Logger and APRS Check-ins
description: How net sessions, check-ins with location snapshots, net control and leave/return stints work in McEmcomm.Net, the PubSub contract (net_session:<id> and nets), and how the receive-only APRS-IS client, filter builder and packet parser turn position reports into check-ins.
tags: [net-logger, aprs, aprs-is, pubsub, check-ins, net-control, liveview]
verified:
  - by: openwiki/0.9.0
    at: 2026-11-29T19:27:26.390Z
sources:
  - id: openwiki-source-623d21656e31ebf3d3869697
    resource: repo://config/runtime.exs
  - id: openwiki-source-eabb0c8e9eb519517e5c57a6
    resource: repo://lib/mc_emcomm_web/active_net.ex
  - id: openwiki-source-115ebdcb14c413bd2ee3071c
    resource: repo://lib/mc_emcomm_web/live/net_live/console.ex
  - id: openwiki-source-112ae89c7ab640ca9e77d8c0
    resource: repo://lib/mc_emcomm_web/live/net_live/show.ex
  - id: openwiki-source-8db048b7a0a03f19039a1932
    resource: repo://lib/mc_emcomm/application.ex
  - id: openwiki-source-dcb2d23172e2ad04ac2afd2e
    resource: repo://lib/mc_emcomm/aprs/client.ex
  - id: openwiki-source-8b5485240fcf9534889ea5cd
    resource: repo://lib/mc_emcomm/aprs/filter.ex
  - id: openwiki-source-2233ac1a8d3f46938774380f
    resource: repo://lib/mc_emcomm/aprs/packet.ex
  - id: openwiki-source-f876933f57c8d63be4dc43b4
    resource: repo://lib/mc_emcomm/net.ex
  - id: openwiki-source-052ff78c3ce089c0be2e0a9b
    resource: repo://lib/mc_emcomm/net/net_checkin.ex
  - id: openwiki-source-f7e03958e519528a282273a2
    resource: repo://lib/mc_emcomm/net/net_session.ex
generated: { by: "openwiki/0.9.0", at: "2026-11-29T19:27:26.390Z" }
---

# Net Logger and APRS Check-ins

The net logger is the live roster and map for radio nets. `McEmcomm.Net` (`lib/mc_emcomm/net.ex`) is the single context that owns sessions (`NetSession`) and check-ins (`NetCheckin`). It also owns the PubSub contract that keeps LiveViews and the APRS-IS client in sync. A separate, receive-only APRS-IS client feeds position beacons into the same context, so a station can check in over the air as well as by hand.

Related pages: [Operations and RSVPs](operations-and-rsvps.md) (nets attach to an operation in progress), [APRS-IS integration](../integrations/aprs-is.md), [MCP connector](../integrations/mcp-connector.md) (tools that call `Net`), and the [net logging and APRS workflow](../workflows/net-logging-and-aprs.md).

## Data model

- **`NetSession`** (`net_sessions`): `name`, `aprs_keyword`, `started_at`, `ended_at`, `notes`. It belongs to `started_by_member`, an optional `net_control_member` and an optional `operation`. A session is "active" while `ended_at` is `nil`.
- **`NetCheckin`** (`net_checkins`): `call_sign`, `member_id` (auto-matched), a location snapshot (`location_name`, `location_point` as PostGIS geometry), `notes`, `recorded_at`, `ended_at`, an `idempotency_key`, and `aprs_call_sign`.
- `aprs_call_sign` holds the full station id with SSID (for example `K4GWA-4`). It is set only by APRS reports and is never cast from user input.
- The keyword is trimmed, 2 to 32 characters, with no whitespace. A partial unique index (`net_sessions_active_aprs_keyword_index`) keeps it unique among active nets.

## Session lifecycle

- **Start.** `start_session/2` accepts only an `:approved` member. It defaults the name to the start date and requires the operation, if any, to be in progress (`Operations.active_id?/1`). The starter becomes the initial net control, and if they have a call sign they are logged as the first check-in. The function then broadcasts `{:nets_changed, :session_started}`.
- **End.** `end_session/1` runs in a transaction that sets `ended_at` and closes every still-open check-in at the same instant, so no check-in outlives its net. It then broadcasts `{:session_ended, session}` on the net topic and `{:nets_changed, :session_ended}`.
- **Rename and keyword.** `rename_session/2` broadcasts `:session_renamed`. `update_aprs_keyword/2` broadcasts `:session_updated` and `{:nets_changed, :keyword}`.
- **Operation assignment.** `assign_operation/2` accepts `nil` to clear the assignment. A non-nil id must pass the same in-progress validation, and the change notifies `:operation`. In the UI, an operation that is already assigned stays selectable even if it has since ended (`assignable_operations/1` in `NetLive.Show`).

## Check-ins, location snapshots and stints

`check_in/2` normalizes the call sign (trim and upcase), matches a `Member` by call sign, stamps `recorded_at`, resolves a location snapshot and broadcasts `{:checkin_added, checkin}`.

The location is chosen by a `location_ref` that the client sends but the server resolves:

| `location_ref` | Resolved snapshot |
| --- | --- |
| blank, absent or `qth` | The matched member's QTH, named "QTH" (empty if no member or no QTH) |
| `default:ID` | A `DefaultLocation` |
| `op:ID` | An `OperationLocation`, only if it belongs to the session's operation |
| `none`, or any unknown or foreign id | No location |

**Stints.** An operator who leaves and returns checks in again. Each stint is its own row, so the log keeps every join and leave with its duration (`NetCheckin.duration_seconds/1` is `nil` while open). `check_out/2` sets `ended_at` and broadcasts `:checkin_updated`. If the operator was net control, the role becomes vacant (`maybe_vacate_net_control/1`).

**Idempotency.** An optional `"idempotency_key"` makes retries safe (used by MCP check-ins). A second insert with the same key on the same net trips `net_checkins_idempotency_key_index`. `check_in/2` then returns the original row and broadcasts nothing.

**Corrections.** `update_checkin/3` can change only the call sign and notes through the changeset. It re-matches the member when the call sign changes. It re-resolves the location only when `location_ref` is non-blank. Otherwise the existing snapshot is kept. The edit notifies `{:nets_changed, :checkin}`.

## Net control

`assign_net_control/2` requires an approved member (otherwise `{:error, :not_approved}`). `vacate_net_control/1` clears the role. The id is set programmatically and never cast from user input. Both broadcast `:session_updated` with a freshly reloaded session. The show page offers "Take net control", a call-sign search modal and "Vacate".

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
  - `McEmcommWeb.ActiveNet` also subscribes to `nets`. It is an `on_mount` hook in every `live_session` that keeps `@active_net` (`latest_active_session/0`) fresh for the header emblem. It re-queries only on `:session_started` and `:session_ended`, and it halts every `{:nets_changed, _}` message. A LiveView that needs those messages must attach its own hook before it.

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
- Latitude must be within ±90 and longitude within ±180. The point is built as `Geo.Point` with `srid: 4326` in lng/lat order.
- `call_sign` is the upcased base call, which is what members are matched on. `station` appends `-SSID` when the SSID is not nil, `""` or `"0"`. A missing comment becomes `""`.

### Position semantics (`Net.record_aprs_position/1`)

The comment is lowercased and checked for each active net's keyword as a case-insensitive substring. Each net is handled independently in a transaction that locks the session row (`FOR UPDATE`) and requires `ended_at` to be `nil`. The outcome is chosen from the open check-in for the base call sign:

1. **Already tracked station** (`aprs_call_sign` equals the sending station): the pin moves, with or without the keyword (`:moved`).
2. **Open check-in and keyword** (manual check-in, or another SSID of the operator): tracking is handed to this exact station and the pin moves (`:tracked`).
3. **No open check-in and keyword**: a new check-in is inserted, with the location named "APRS", the member auto-matched and `aprs_call_sign` set (`:inserted`).
4. Otherwise nothing happens. Beacons from the operator's other SSIDs, such as a home station, are ignored unless they send the keyword. A net that ended mid-flight rolls back and is never revived.

`:inserted` and `:moved` produce `{:checkin_added, _}` and `{:checkin_updated, _}` respectively on the net topic. `:tracked` produces `{:checkin_updated, _}`. `:inserted` and `:tracked` also send `{:nets_changed, :aprs_checkin}`, because the tracked-station set changed. Plain moves do not. The row lock makes processing idempotent when two app instances receive the same packet during a blue-green overlap. Tracking ends when the operator leaves or the net ends, since `aprs_filter_inputs/0` only lists stations from open check-ins in active nets.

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
- **`NetLive.Show`** (`/app/net/:id`) is the live roster and map. It supports rename, keyword and operation editing, net control, check-in with a location choice, edit and "Leave", and ending the net. The roster shows an "APRS · station" badge for APRS-tracked rows and the join, leave and duration for each stint. While a net is live, the map shows only open check-ins. After the net ends, it shows everyone who checked in with a location. Markers are de-duplicated by call sign and coordinates.

Other entry points call the same context: the MCP tools `start_net`, `end_net`, `add_checkin`, `list_active_nets` and `list_net_checkins` use `Net.start_session/2`, `end_session/1`, `check_in/2` (with idempotency keys), `list_active_sessions/0` and `get_session/1`. `get_session/1` returns `nil` for an unknown id instead of raising.

## Tests

`test/mc_emcomm/net_test.exs` and `test/mc_emcomm/net_aprs_test.exs` cover the context, including APRS semantics. `test/mc_emcomm/aprs/client_test.exs` runs the client against a fake server. LiveView tests are under `test/mc_emcomm_web/live/net_live`.

## Safe-change notes

- Any new change that affects the APRS filter inputs must call `notify_nets_changed/2` or `broadcast_nets_changed/1`. Otherwise the client only learns of it at the next 60 s refresh.
- Keep `aprs_call_sign` and the net control id uncast from user input.
- Swap parsers inside `Packet` only. `Net` depends only on its position map.
