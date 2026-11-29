---
type: integration
title: APRS-IS Integration
description: How McEmcomm keeps one receive-only APRS-IS TCP connection, including env-var configuration, idle versus connected behavior, debounced filter updates, reconnect backoff, and how to test it against a fake server.
tags: [aprs, aprs-is, tcp, genserver, net-logger, configuration, reconnect, testing]
verified:
  - by: openwiki/0.9.0
    at: 2026-11-29T19:27:26.390Z
sources:
  - id: openwiki-source-623d21656e31ebf3d3869697
    resource: repo://config/runtime.exs
  - id: openwiki-source-fa15ffc6f9454a0d3c49d23a
    resource: repo://config/test.exs
  - id: openwiki-source-50b78d4ee333d20a569d0118
    resource: repo://fly.toml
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
  - id: openwiki-source-31fbaa3e8a724cc3176174ad
    resource: repo://test/mc_emcomm/aprs/client_test.exs
generated: { by: "openwiki/0.9.0", at: "2026-11-29T19:27:26.390Z" }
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

`Packet.position_report/1` accepts only position-bearing packet types: plain, compressed, timestamped, with or without messaging, and both Mic-E variants. Status, message, object, item, telemetry, weather, `#` comment lines, unparseable lines and out-of-range coordinates are all dropped as `:error`. A parser crash on a hostile line is also treated as `:error`.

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

### Single always-on machine

The client is started by the supervision tree in `lib/mc_emcomm/application.ex`, unless `:start_aprs_client` is false (`config/test.exs` sets it false). It runs as an ordinary in-process child, so the app must stay running on an always-on machine. `fly.toml` sets `min_machines_running = 1` and a comment there notes that auto-stop would otherwise stop background work. If the machine were stopped, no packets would arrive and no check-ins or pin moves could be recorded.

Deploys are blue-green (`strategy = "bluegreen"`), so two instances briefly run and both receive the same packets. `record_aprs_position/1` is idempotent: it handles each net in its own transaction under a row lock on the session. Two instances, or a packet racing `end_session/1`, converge on one row and never revive an ended net.

## What the filter contains

`Filter.build(points, stations, radius_km)` returns a space-joined list of terms. The server ORs the terms.

- `r/LAT/LON/KM` for each distinct point. Coordinates are rounded to 3 decimals, de-duplicated, and sorted.
- `b/CALL-SSID` for each tracked station. IDs are upcased, validated against `^[A-Z0-9-]+$`, de-duplicated, and sorted. Budlist terms name the exact station, so an operator's home station under another SSID is not delivered to the net logger.
- With no points, the result is `""`, meaning there is no net to listen for.
- A filter longer than 400 bytes logs a warning, because aprsc and javAPRSSrvr may truncate the login or `#filter` line.

The inputs come from `Net.aprs_filter_inputs/0`. It returns `{[], []}` when no session is active. Otherwise it returns all default locations plus the locations of each active net's operation, together with the `aprs_call_sign` of every open check-in in an active net. Output is sorted, so an unchanged situation yields a byte-identical filter, which the refresh logic relies on.

Wire formats:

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

- Any `{:nets_changed, _reason}` message cancels the pending refresh timer and schedules `:refresh` in **500 ms**. A burst of changes, such as a net starting and net control checking in, or one packet touching several nets, therefore collapses into one refresh shortly after the last change. `Net` also broadcasts this event after an APRS check-in or tracking change (`:aprs_checkin`), which is how a newly tracked station gains its `b/` term.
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
- Anything that changes active nets or tracked stations must broadcast `{:nets_changed, reason}`, or the filter is updated only at the next 60 s refresh.
