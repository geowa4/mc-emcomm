---
type: integration
title: APRS-IS Integration
description: How McEmcomm keeps one receive-only APRS-IS TCP connection, including env-var configuration, idle versus connected behavior, debounced filter updates, reconnect backoff, and how to test it against a fake server.
tags: [aprs, aprs-is, tcp, genserver, net-logger, configuration, reconnect, testing]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-26T20:26:10.408Z
sources:
  - id: openwiki-source-623d21656e31ebf3d3869697
    resource: repo://config/runtime.exs
  - id: openwiki-source-fa15ffc6f9454a0d3c49d23a
    resource: repo://config/test.exs
  - id: openwiki-source-9a6c9172ffd422ba23b4cb0b
    resource: repo://deploy/do/app.service
  - id: openwiki-source-eabb0c8e9eb519517e5c57a6
    resource: repo://lib/mc_emcomm_web/active_net.ex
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
  - id: openwiki-source-f876933f57c8d63be4dc43b4
    resource: repo://lib/mc_emcomm/net.ex
  - id: openwiki-source-052ff78c3ce089c0be2e0a9b
    resource: repo://lib/mc_emcomm/net/net_checkin.ex
  - id: openwiki-source-e686eefac9f35141f04194ef
    resource: repo://lib/mc_emcomm/tactical_call_sign.ex
  - id: openwiki-source-19fbc20699a8fb92055ed928
    resource: repo://mix.exs
  - id: openwiki-source-c193d40a6466211099cf8338
    resource: repo://SPEC.md
  - id: openwiki-source-31fbaa3e8a724cc3176174ad
    resource: repo://test/mc_emcomm/aprs/client_test.exs
  - id: openwiki-source-784219a598707e26d0678d23
    resource: repo://test/mc_emcomm/aprs/packet_test.exs
  - id: openwiki-source-c445b1cac273290deae40632
    resource: repo://test/mc_emcomm/net_test.exs
generated: { by: "claude-code", at: "2026-12-26T20:26:10.408Z" }
---

# APRS-IS Integration

`McEmcomm.Aprs.Client` is the application's only link to the APRS Internet System (APRS-IS). It is a single supervised `GenServer` that holds **one receive-only TCP connection** for the whole app. Every position report that passes the server-side filter goes to `McEmcomm.Net.record_aprs_position/1`. That function decides what the report means for each active net. See [Net Logger](../concepts/net-logger.md) for the check-in semantics and [Net logging and APRS](../workflows/net-logging-and-aprs.md) for the end-to-end workflow.

## Components and responsibilities

| Module | Role |
| --- | --- |
| `McEmcomm.Aprs.Client` (`lib/mc_emcomm/aprs/client.ex`) | Owns the socket, timers, filter state, reconnect and backoff. |
| `McEmcomm.Aprs.Filter` (`lib/mc_emcomm/aprs/filter.ex`) | Pure functions that build the filter string, the login line, and the `#filter` line. |
| `McEmcomm.Aprs.Packet` (`lib/mc_emcomm/aprs/packet.ex`) | The only module that parses raw lines (via the `aprs` package). It returns a position map or `:error`. |
| `McEmcomm.Net` | Supplies filter inputs (`aprs_filter_inputs/0`), broadcasts `{:nets_changed, reason}`, and applies positions. |
| `McEmcomm.Net.NetCheckin` (`lib/mc_emcomm/net/net_checkin.ex`) | The check-in row. `aprs_call_sign` is set only by `aprs_position_changeset/3` from a position report and is never cast from user input. |
| `McEmcomm.TacticalCallSign` (`lib/mc_emcomm/tactical_call_sign.ex`) | Normalizes and validates the optional tactical name a station goes by on a net. It is not an APRS concept, but APRS-created check-ins take part in it. |
| `McEmcommWeb.ActiveNet` (`lib/mc_emcomm_web/active_net.ex`) | LiveView `on_mount` hook that also listens to `{:nets_changed, reason}`. |

`Packet.position_report/1` accepts only position-bearing packet types: plain, compressed, timestamped, with or without messaging, and both Mic-E variants. Status, message, object, item, telemetry, weather, `#` comment lines, unparseable lines and out-of-range coordinates are all dropped as `:error`. A parser crash on a hostile line is also treated as `:error`.

The parser is the `aprs` package, version 2 (GPL-3.0-or-later, which is part of why this project is GPL-3.0). Three details matter when changing `Packet` or the dependency:

- Only the line ending is stripped before parsing, not other trailing whitespace: the last bytes of a compressed position are data and may be spaces. The comment is trimmed after parsing.
- Lower-case hemisphere letters (`4309.40n/07736.50w`) are valid. Version 1 lost them and put the station in the wrong hemisphere, so `packet_test.exs` keeps cases for them.
- A `!` position may start late in a packet, within the first 40 bytes, as some digipeaters send it.

## Configuration

`config/runtime.exs` builds `config :mc_emcomm, :aprs` from environment variables:

| Env var | Config key | Default |
| --- | --- | --- |
| `MC_EMCOMM_APRS_SERVER` | `:server` | `rotate.aprs2.net` |
| `MC_EMCOMM_APRS_PORT` | `:port` | `14580` (the filtered feed port) |
| `MC_EMCOMM_APRS_CALLSIGN` | `:call_sign` | `WB2EOC` |
| `MC_EMCOMM_APRS_PASSCODE` | `:passcode` | `-1` |
| `MC_EMCOMM_APRS_RADIUS_KM` | `:radius_km` | `25` |

- **Receive-only.** The default passcode `-1` is the unverified APRS-IS login. The call sign is only how the client identifies itself to the server. The client writes only the login line and `#filter` commands and never transmits packets.
- Port and radius are parsed with `String.to_integer/1`, so a non-integer value fails at boot.
- `start_link/1` options override the config (`:host`, `:port`, `:call_sign`, `:passcode`, `:radius_km`, plus `:refresh_ms`, `:connect_timeout_ms`, `:idle_timeout_ms`, and `:name`). This is what the tests use. Note that the option is `:host` while the config key is `:server`.
- Other deployment settings are covered in [Deployment and configuration](../operations/deployment-and-configuration.md).

### Single always-on instance

The client is started by the supervision tree in `lib/mc_emcomm/application.ex`, unless `:start_aprs_client` is false (`config/test.exs` sets it false). It runs as an ordinary in-process child, so the app must stay running continuously (`SPEC.md` §16 lists the APRS client among the background processes that require it). On the DigitalOcean stage droplet the release runs as the systemd unit `app.service` with `Restart=always`, enabled at boot. If the app were stopped, no packets would arrive and no check-ins or pin moves could be recorded.

The same position report can arrive more than once (a late digipeated copy, a beacon repeated unchanged). `record_aprs_position/1` is idempotent: it handles each net in its own transaction under a row lock on the session, so a repeat only rewrites the point already recorded, and a repeated packet or one racing `end_session/1` converges on one row and never revives an ended net. The single-node stage deploy restarts in place, so two app instances do not normally receive packets side by side.

## What the filter contains

`Filter.build(points, stations, radius_km)` returns a space-joined list of terms. The server ORs the terms.

- `r/LAT/LON/KM` for each distinct point. Coordinates are rounded to 3 decimals, de-duplicated, and sorted.
- `b/CALL-SSID` for each tracked station. IDs are upcased, validated against `^[A-Z0-9-]+$`, de-duplicated, and sorted. Budlist terms name the exact station, so an operator's home station under another SSID is not delivered to the net logger.
- With no points, the result is `""`, meaning there is no net to listen for.
- A filter longer than 400 bytes logs a warning, because aprsc and javAPRSSrvr may truncate the login or `#filter` line.

The inputs come from `Net.aprs_filter_inputs/0`. It returns `{[], []}` when no session is active. Otherwise it returns all default locations plus the locations of each active net's operation, together with the `aprs_call_sign` of every open check-in in an active net. Output is sorted, so an unchanged situation yields a byte-identical filter, which the refresh logic relies on.

## What a position report does to a net

`Net.record_aprs_position/1` runs once per active net, case-insensitively matching the packet comment against that net's `aprs_keyword`. Inside a transaction that locks the session row (`FOR UPDATE`) and skips an already-ended net, it picks one outcome by the call sign's open check-in:

| Open check-in for the call sign | Keyword in comment? | Outcome | PubSub message on the net |
| --- | --- | --- | --- |
| Its `aprs_call_sign` equals this station | either | `:moved`, updates the pin | `{:checkin_updated, _}` |
| Exists (manual, or tracked under another SSID) | yes | `:tracked`, hands tracking to this station | `{:checkin_updated, _}` |
| None | yes | `:inserted`, new check-in | `{:checkin_added, _}` |
| Anything else | no | ignored (`:no_match`) | none |

The moved or tracked check-in gets `location_name: "APRS"` and the packet point. Only `:inserted` and `:tracked` also send `{:nets_changed, :aprs_checkin}`.

### Tactical call signs on APRS check-ins

A tactical call sign (for example `SAG1`) is the name a station goes by on a net. It is at most 32 characters. `TacticalCallSign.normalize/1` trims it, collapses inner whitespace and turns a blank into `nil`. Comparison is case-insensitive (`same?/2`), though the name keeps the case typed. `NetCheckin.display_name/1` shows the tactical name when present and the call sign otherwise.

- **Inheritance on APRS insert.** `insert_aprs_checkin/4` has no operator to type a name, so it fills `tactical_call_sign` from `inherited_tactical_call_sign/3`. That is the name from the station's most recent stint on this net, otherwise the name planned for the matched member on the net's operation (`Operations.planned_tactical_call_sign/2`). A candidate that another open check-in on the net already holds is dropped, not refused. A keyword beacon therefore never fails because of a name clash. `net_test.exs` covers this ("an APRS check-in takes the planned name too").
- **Manual entry is stricter.** `check_in/2` and `update_checkin/3` refuse a name that a different call sign holds on an open check-in of the same net, with the error "is already in use on this net by ...". The same call sign may hold it on a second open check-in, and a name becomes free when its holder checks out. `update_checkin/3` also refuses a call sign correction that would put one name on two stations on the air.
- **Moving or tracking never touches the name.** `aprs_position_changeset/3` changes only `aprs_call_sign`, `location_name` and `location_point`. A name set by net control survives the station's beacons.
- **Planning on assignment.** `assign_operation/2` names stations already on the air that have no tactical call sign and whose member the operation plans for, skipping names already held, and then sends `:operation`.
- `set_tactical_call_sign/3` renames the open check-in for a call sign, and returns `{:error, :not_on_net}` when there is none.

See [Tactical call signs and nearest stations](../concepts/tactical-call-signs-and-nearest-stations.md) for the user-facing behavior.

### Active-net header (`ActiveNet`)

`McEmcommWeb.ActiveNet` is mounted in every `live_session`. It subscribes to `Net.subscribe_nets/0` and reassigns `@active_net` from `Net.latest_active_session/0` only for the `:session_started` and `:session_ended` reasons. Check-in, keyword, operation and `:aprs_checkin` events cannot change which net is latest, so it drops them. Its hook halts the message, so a LiveView that needs the other reasons must attach its own hook first with `ActiveNet.attach_before/3` (`OperationLive.Show` does this) and return `{:cont, socket}`.

## Wire formats

```
user <call> pass <passcode> vers mc_emcomm <app vsn> filter <filter>\r\n
#filter <filter>\r\n
```

## Lifecycle

```mermaid
stateDiagram-v2
    [*] --> idle
    idle --> connecting: refresh finds a non-empty filter and connect fails
    idle --> connected: refresh finds a non-empty filter and connect succeeds
    connecting --> connected: backoff timer fires and connect succeeds
    connecting --> connecting: connect fails, backoff doubles
    connected --> connected: changed filter sent as hash filter line
    connected --> connecting: closed, error, send failure or idle timeout
    connected --> idle: filter becomes empty
    connecting --> idle: filter becomes empty
```

Client status transitions (`:idle`, `:connecting`, `:connected`).

### Idle and active

- `init/1` subscribes to `Net.subscribe_nets/0`, schedules the periodic refresh, and continues into `refresh/1`. It never queries the database inside `init`.
- `refresh/1` rebuilds the filter and compares it with the one in force:
  - **Empty filter:** it logs "idle", closes any socket, cancels the idle and connect timers, and sets status `:idle`. With no active net the client holds no connection to APRS-IS.
  - **Same filter:** if idle it connects, otherwise it does nothing.
  - **Changed filter while `:connected`:** it sends `#filter ...` over the open socket. There is no reconnect. A failed send is treated as a lost connection.
  - **Changed filter while `:connecting`:** it only stores the filter. The pending connect uses the latest filter in its login line.
  - **Changed filter while `:idle`:** it connects.
- A database error or exit while building the filter is logged and swallowed (`:error`), and the state is kept. The next refresh retries, so a database blip cannot crash-loop the supervisor.

### Debounce and refresh

- Any `{:nets_changed, _reason}` message cancels the pending refresh timer and schedules `:refresh` in **500 ms**. A burst of changes, such as a net starting and being assigned an operation, or one packet touching several nets, therefore collapses into one refresh shortly after the last change.
- `Net` broadcasts the event with these reasons: `:session_started`, `:session_ended`, `:keyword` (`update_aprs_keyword/2`), `:checkin` (`update_checkin/3`, which also covers `set_tactical_call_sign/3`, and `check_out/2`), `:operation` (`assign_operation/2`), and `:aprs_checkin`. The `notify_nets_changed/2` helper broadcasts only on `{:ok, _}` results, so a refused edit does not wake the client. The MCP tools `set_net_aprs_keyword`, `set_net_operation`, `edit_checkin` and `check_out_station` call these functions, so a change made through the connector refreshes the filter the same way.
- `:aprs_checkin` is sent after an APRS packet inserts a check-in or hands tracking to a new station (`:inserted` or `:tracked`), which is how a newly tracked station gains its `b/` term. A plain pin move (`:moved`) does not change the filter inputs and sends no event.
- A tactical call sign rename goes through `update_checkin/3`, so it triggers a refresh. The filter does not contain tactical names, so that refresh finds an unchanged filter and does nothing on the wire. A manual `check_in/2` sends no `:nets_changed` at all, because a check-in without an `aprs_call_sign` cannot change the filter.
- A `:periodic_refresh` every **60 s** (`refresh_ms`) runs the same refresh as a safety net against missed events. It also covers the case where the server dropped the connection while the filter was unchanged.

### Reconnect and backoff

- Connection failures, and `:tcp_closed`, `:tcp_error`, send failures and idle timeouts on an open socket, all go through `schedule_connect/1`. It sets status `:connecting`, starts a `:connect` timer using the current backoff, and doubles the backoff up to the cap.
- Backoff starts at **1 s** and caps at **60 s**. It resets to 1 s only after a successful connect and login send.
- Connect timeout defaults to 10 s. Socket options are `:binary, packet: :line, active: :once, keepalive: true, send_timeout: 5_000`. Each received line re-arms `active: :once`, which gives backpressure.
- **Idle timeout:** the default of 120 s with no line at all, including server `#` comment lines, counts as a dead connection. The client closes it and reconnects with backoff.
- After a drop the client reconnects with the *current* filter. Messages from sockets already closed are ignored.
- A refresh that finds an empty filter cancels the reconnect timer and returns to idle.

### Inbound lines

- `# logresp ...` is logged at info, other `#` lines at debug.
- Anything else goes to `Packet.position_report/1`. A parsed position goes to `Net.record_aprs_position/1`. Exceptions and exits in handling are logged and do not kill the client.

## Testing

`config/test.exs` disables the app-level client because it would open a real socket and query outside the SQL sandbox. `test/mc_emcomm/aprs/client_test.exs` instead starts its own client under `start_supervised!`. The test uses `async: false` with shared sandbox mode, and it runs against a **fake server**. The fake server is a local `:gen_tcp.listen(0, packet: :line, active: false, ip: {127,0,0,1})` socket whose ephemeral port is passed as `:port`. Tests set `refresh_ms` to one hour so that only the event-driven path is exercised.

Covered behaviors:

1. **Idle:** with no active net, status is `:idle`, the filter is `""`, and nothing connects to the listener.
2. **Full flow:** starting a net triggers a connection. The login line is asserted exactly, for example `user WB2EOC pass -1 vers mc_emcomm 0.1.0 filter r/43.157/-77.609/25`. The fake server sends a `# logresp` line, garbage, a status-only packet carrying the keyword (ignored), and a position packet carrying the net keyword. This produces a `{:checkin_added, ...}` broadcast with `aprs_call_sign: "W2XYZ-9"`. The client then pushes `#filter ... b/W2XYZ-9` on the same socket. Ending the net empties the filter, the client hangs up, and the status returns to `:idle`.
3. **Reconnect:** after the server closes the socket, the client reconnects with the current filter and logs "reconnecting".

Testing tips: `Client.state/1` returns `%{status, filter}` for assertions. Shorten `connect_timeout_ms` and `idle_timeout_ms` to test timeouts. Filter string formatting can be tested without any socket because `Aprs.Filter` is pure.

## Changing it safely

- Keep the client receive-only. A non-`-1` passcode only changes the login. The client has no code path that transmits packets.
- Extend what is listened for by changing `Net.aprs_filter_inputs/0` and `Filter`, not the socket handling. Mind the roughly 400-byte limit when adding terms.
- Support for new packet types belongs in `Packet`, where `@position_types` is the allowlist. Whether a packet counts as a check-in belongs in `Net.record_aprs_position/1`.
- Anything that changes active nets or tracked stations must broadcast `{:nets_changed, reason}`, or the filter is updated only at the next 60 s refresh. If you add a reason, check whether `ActiveNet` needs to react; it handles only `:session_started` and `:session_ended`.
- Keep `aprs_call_sign` out of the casts in `NetCheckin`, so only position reports can set the exact station that is tracked.
- Tactical names are not part of the filter and APRS inheritance must stay non-failing. If you change `inherited_tactical_call_sign/3`, keep the drop-on-clash behavior so a beacon is never rejected.
