---
type: workflow
title: "Workflow: Running a Net"
description: Step-by-step flow of running a net in the app, from starting a session through the net console and live show view, manual and APRS-driven check-ins, net control hand-offs, to ending the net.
tags: [workflow, net-logger, aprs, liveview, check-ins]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-27T00:32:13.457Z
sources:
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
  - id: openwiki-source-b29fe746b14b8341f38f3b62
    resource: repo://lib/mc_emcomm/mcp/tools/add_checkin.ex
  - id: openwiki-source-9cd77c6023a8c3c0dd6d5183
    resource: repo://lib/mc_emcomm/mcp/tools/check_out_station.ex
  - id: openwiki-source-9e05d0d8cb5f0f24a0170003
    resource: repo://lib/mc_emcomm/mcp/tools/checkin_location.ex
  - id: openwiki-source-f0b6e3b9d356cd0a55af7f7d
    resource: repo://lib/mc_emcomm/mcp/tools/edit_checkin.ex
  - id: openwiki-source-cfe7f6d06dfc9af5a0f266e5
    resource: repo://lib/mc_emcomm/mcp/tools/end_net.ex
  - id: openwiki-source-38cb76ab9fa769fca68c9f56
    resource: repo://lib/mc_emcomm/mcp/tools/set_net_tactical_call_sign.ex
  - id: openwiki-source-f876933f57c8d63be4dc43b4
    resource: repo://lib/mc_emcomm/net.ex
  - id: openwiki-source-052ff78c3ce089c0be2e0a9b
    resource: repo://lib/mc_emcomm/net/net_checkin.ex
  - id: openwiki-source-f7e03958e519528a282273a2
    resource: repo://lib/mc_emcomm/net/net_session.ex
  - id: openwiki-source-771f97fd17492c9073b2c29c
    resource: repo://test/mc_emcomm/mcp/net_checkin_tools_test.exs
generated: { by: "claude-code", at: "2026-12-27T00:32:13.457Z" }
---


# Workflow: Running a Net

A "net" is a live on-air session (`McEmcomm.Net.NetSession`) with a roster of check-ins (`McEmcomm.Net.NetCheckin`). All state changes go through the `McEmcomm.Net` context, which writes to the database and then broadcasts over Phoenix PubSub. Three kinds of clients drive it, and two kinds of subscribers react to it. For the data model and concepts see [Net Logger](../concepts/net-logger.md); for the APRS-IS connection itself see [APRS-IS](../integrations/aprs-is.md); for the tool surface see [MCP Connector](../integrations/mcp-connector.md).

## Actors and entrypoints

| Actor | Entrypoint | Calls |
| --- | --- | --- |
| Member in a browser | `McEmcommWeb.NetLive.Console` at `/app/net` (start, list) and `McEmcommWeb.NetLive.Show` at `/app/net/:id` (run the net) | `Net.start_session/2`, `check_in/2`, `check_out/1`, `end_session/1`, ... |
| MCP client (e.g. an AI assistant) | `start_net`, `add_checkin`, `end_net` tools (`McEmcomm.MCP.Tools.*`) | the same `Net` functions |
| APRS station | position beacon read by `McEmcomm.Aprs.Client` | `Net.record_aprs_position/1` |

Subscribers: every connected `NetLive.Show` process (per-net topic) and the single `Aprs.Client` GenServer (global `nets` topic).

```mermaid
sequenceDiagram
    participant Web as NetLive Console/Show
    participant MCP as MCP tools
    participant Net as McEmcomm.Net
    participant DB as Postgres
    participant PS as PubSub
    participant Viewers as NetLive.Show viewers
    participant Aprs as Aprs.Client
    participant IS as APRS-IS server

    Web->>Net: start_session / check_in / check_out / end_session
    MCP->>Net: the same functions, one per net tool
    Net->>DB: write session or check-in
    Net->>PS: net_session topic message
    PS-->>Viewers: checkin_added, checkin_updated, session_updated, session_ended
    Net->>PS: nets topic nets_changed
    PS-->>Aprs: nets_changed (debounced 500 ms)
    Aprs->>Net: aprs_filter_inputs()
    Aprs->>IS: #filter line (or connect / go idle)
    IS-->>Aprs: position packets
    Aprs->>Net: record_aprs_position()
    Net->>DB: locked transaction per active net
    Net->>PS: checkin_added / checkin_updated
```

The diagram shows writers feeding `McEmcomm.Net`, the two PubSub topics, and the loop that keeps the APRS-IS filter in line with the nets on the air.

## 1. Starting a net

- **Who:** only an approved member (`%Member{status: :approved}`) can start a net. The console shows a flash error otherwise; the MCP tool uses `approved_member/1` and requires the member scope and role.
- **Inputs:** a name (defaults to today's date; the console computes it from the browser's `tz_offset_minutes` connect param so it is the operator's local date, while `Net.put_default_name` falls back to the UTC date), a mandatory **APRS keyword**, and an optional operation.
- **Keyword rules** (`NetSession.aprs_keyword_changeset`): trimmed, 2–32 characters, no whitespace, and unique among *active* nets via the partial unique index `net_sessions_active_aprs_keyword_index`. The keyword is matched later as a case-insensitive substring of an APRS comment, which is why it must be a single word.
- **Operation:** only an operation whose window contains "now" may be assigned (`Operations.active_id?/1`, surfaced as "must be in progress"). The console lists only operations active at the present time.
- **Side effects of `Net.start_session/2`:** inserts the session with `started_by_member_id` and `started_at`; sets `net_control_member_id` to the starter; if the member has a call sign, checks them in as the first roster row through the ordinary `check_in/2` path (so the starter also picks up any tactical call sign planned for them on the operation; a member without a call sign can still run a net but is absent from the roster); broadcasts `{:nets_changed, :session_started}`.
- The console then navigates to `/app/net/:id`.

## 2. Checking stations in

All paths converge on `Net.check_in/2` (manual and MCP) or `Net.record_aprs_position/1` (APRS).

### Web and MCP: `Net.check_in/2`

1. The call sign is trimmed and upper-cased by the changeset; `match_member/1` looks up a `Member` by call sign and links `member_id` if found.
2. A **location snapshot** is stored on the row (`location_name`, `location_point`), resolved server-side from a `location_ref`: `"qth"` (default, the matched member's home point), `"none"`, `"default:ID"` (a catalog default location) or `"op:ID"` (a location of the net's own operation). Unknown ids, or operation locations belonging to a different operation, produce an empty location rather than an error.
3. A **tactical call sign** (the name a station goes by on the net, such as `SAG1`) is resolved: an explicit `tactical_call_sign` wins; otherwise the station keeps the one from its last stint on this net, or else takes the one the net's operation plans for the matched member (`Operations.planned_tactical_call_sign/2`). An explicit name already held by a *different* call sign with an open check-in on the net is refused with a changeset error; an inherited name that someone else has since taken is silently dropped instead. See [Tactical Call Signs and Nearest Stations](../concepts/tactical-call-signs-and-nearest-stations.md).
4. The row is inserted and `{:checkin_added, checkin}` is broadcast on `net_session:<id>`.
5. Note that `check_in/2` itself does **not** broadcast `:nets_changed` (only start, end, update, check-out, keyword, operation and APRS changes do).

The MCP `add_checkin` tool adds several guards around this: the net must exist (`Net.get_session/1` returns `nil`, so the tool answers "not found" instead of crashing), it must still be on the air (an ended net returns an error telling the caller to start a new one), its optional `tactical_call_sign` is passed straight through to `Net.check_in/2`, and its human-friendly `location` argument is mapped to a `location_ref` by case-insensitive name match against catalog locations and then the net's operation locations, with an error listing the valid names when nothing matches. Its `idempotency_key` is passed through: `Net.check_in/2` looks for the key on the net first, with the net's row locked, and returns the originally created row with **no** broadcast; the unique index `net_checkins_idempotency_key_index` backs that up. The tool is annotated idempotent for this reason.

### APRS: position beacons

A station checks in by beaconing the net's keyword in the comment of an APRS position packet.

1. `Aprs.Client` receives a line and passes it to `Aprs.Packet.position_report/1`, which accepts only position data types (plain, compressed, timestamped, Mic-E), validates coordinates, and returns the full station id with SSID (`K4GWA-4`), the base call sign (`K4GWA`), the point and the comment. Status, message, object, weather, etc. are dropped.
2. `Net.record_aprs_position/1` lower-cases the comment and, for **each active net**, checks whether it contains that net's keyword, then runs a per-net transaction that takes a `FOR UPDATE` row lock on the session (only if it is still not ended) and loads the station's open check-in (matched by base call sign):

| Situation | Outcome | Broadcast |
| --- | --- | --- |
| Open check-in whose `aprs_call_sign` equals this exact station | `:moved`, pin moves, keyword not needed | `checkin_updated` |
| Open check-in (manual, or tracked under another SSID) and keyword present | `:tracked`, pin moves and this station becomes the tracked one | `checkin_updated` plus `nets_changed(:aprs_checkin)` |
| No open check-in and keyword present | `:inserted`, new row with location name `"APRS"`, `aprs_call_sign` set and an inherited or planned tactical call sign | `checkin_added` plus `nets_changed(:aprs_checkin)` |
| Anything else (no keyword, untracked station) | ignored | none |

Consequences worth knowing: a home station and a mobile beacon under different SSIDs never move each other's pin; only the SSID that sent the keyword is tracked, and its later beacons keep moving the pin without the keyword until the operator leaves or the net ends. The row lock means a repeated packet (a late digipeated copy, a beacon repeated unchanged), or a packet racing `end_session/1`, converges on one row and never revive an ended net (the transaction rolls back with `:ended`).

## 3. Net control

- The starter is the initial net control operator. In `NetLive.Show`, a viewer can **Take net control**, **Change** (a modal that searches members by call sign), or **Vacate**.
- `Net.assign_net_control/2` accepts only members who are approved at that moment (otherwise `{:error, :not_approved}` and a flash); `vacate_net_control/1` sets it to `nil`. The id is never cast from user input.
- Both broadcast `{:session_updated, session}` with a freshly reloaded session.
- If the net control operator **leaves** (see below), the role is vacated automatically; this runs only while the net is still active and only when the check-in's member is the current net control. It is also vacated when the member stops being approved (`Net.release_net_control/1`).

## 4. Leaving and returning

- **Leave** (`Net.check_out/2`) sets `ended_at` on the open check-in, keeping its start time so the roster shows joined, left and duration. It vacates net control if applicable, broadcasts `{:checkin_updated, ...}` and `:nets_changed(:checkin)`. The Leave button only shows for open rows on a live net, and the LiveView ignores a stale click on an already-ended row. `check_out/2` returns a check-in that is already closed as it is, with the end it has, and broadcasts nothing.
- **Return**: the operator simply checks in again. Each stint is its own `NetCheckin` row, so the log preserves every join and leave. Via APRS, the same happens automatically: once the old row is closed there is no open check-in, so the next keyword beacon inserts a new row.
- **Edits** (`Net.update_checkin/3`): call sign, tactical call sign and notes can be corrected; the member link is re-matched when the call sign changes, and a non-blank `location_ref` re-resolves the snapshot (blank or absent keeps the existing one, and the edit form's `"qth"`/`"none"` values are explicit choices). A present `tactical_call_sign` renames the station, or clears it when blank, and is refused if another station on the air holds it. Correcting only the call sign of a named station that is still on the air is refused for the same reason, if it would leave two stations with one name. It broadcasts `checkin_updated` and `nets_changed(:checkin)`.
- **From MCP:** `check_out_station` and `edit_checkin` act on a check-in id from `list_net_checkins`, through `check_out/2` and `update_checkin/3`. `edit_checkin` also works after the net has ended.
- **Naming a station from MCP:** `Net.set_tactical_call_sign/3` (used by the `set_net_tactical_call_sign` tool) finds the call sign's open check-in and goes through `update_checkin/3`; it returns `{:error, :not_on_net}` when there is none.

## 5. Ending the net

`Net.end_session/1` runs a transaction that sets the session's `ended_at` and sets the same `ended_at` on every still-open check-in, so no check-in outlives its net. Only after a successful commit does it broadcast `{:session_ended, ended}` and `{:nets_changed, :session_ended}`. Any approved member may end a net from the page or the `end_net` tool; the MCP tool is a no-op for an already-ended net so retries are safe, because it skips the call. `Net.end_session/1` itself answers `{:error, :ended}` for an ended net, and `NetLive.Show` routes that result to its net-has-ended handling. After ending, `NetLive.Show` hides check-in controls and the map switches from "currently on frequency" to "everyone who checked in with a known location".

Other session edits: rename (`:session_renamed`, no nets broadcast), keyword change (`update_aprs_keyword/2`, uniqueness re-checked, `session_updated` plus `nets_changed(:keyword)`), and operation (re)assignment (`assign_operation/2`, which re-validates that the operation is in progress, then gives every station on the air that has no tactical call sign the one the operation plans for its member, skipping names already taken; broadcasts `session_updated` plus `nets_changed(:operation)`).

The connector has a tool for each: `rename_net` (also after the end), `set_net_aprs_keyword` and `set_net_operation`, and `assign_net_control` and `vacate_net_control` for §3 above. `list_past_nets` finds an ended net's id. See [MCP Connector](../integrations/mcp-connector.md#net-logger-tools).

## 5a. Nearest stations

While a net is live, `NetLive.Show` offers a "Nearest to" panel. The chosen place is a ref (`default:ID` or `op:ID`, resolved by `Net.nearest_target/2` with the same rules as check-in locations) or a point picked on a map. `Net.nearest_stations/3` ranks the net's open check-ins that carry a position by `ST_Distance` (geography, meters), ties broken by call sign, counting a call sign once at its most recent open check-in, and reports an `unlocated_count` of stations with no position. The ranking is recomputed inside `assign_markers/1`, so it follows every check-in, APRS move and operation change that reaches the page; a place that stops resolving (for example its operation was unassigned) clears the choice, and an ended net shows no ranking.

## 6. PubSub fan-out

Two topics, both on `McEmcomm.PubSub`:

| Topic | Subscribe | Messages | Consumer |
| --- | --- | --- | --- |
| `net_session:<id>` | `Net.subscribe/1` | `{:checkin_added, c}`, `{:checkin_updated, c}`, `{:session_updated, s}`, `{:session_renamed, s}`, `{:session_ended, s}` | `NetLive.Show.handle_info/2` |
| `nets` | `Net.subscribe_nets/0` | `{:nets_changed, reason}` where reason is `:session_started`, `:session_ended`, `:keyword`, `:operation`, `:checkin`, `:aprs_checkin` | `Aprs.Client` |

`NetLive.Show` subscribes only when the socket is connected. Handlers append or replace the check-in in `@session.checkins` and recompute map markers (`assign_markers/1`): live nets show only open check-ins; ended nets show all; markers are de-duplicated by call sign and coordinates, titled with the tactical call sign when the station has one, and joined by a "Nearest to" marker when a place is chosen. While the net is live, a new or changed check-in that matches no member also starts a license lookup in the background (`identify_guests/2`, see [Call-Sign License Lookup](../integrations/call-sign-lookup.md)); the roster never waits for it. Because the originating LiveView also receives its own broadcast, the `check_in` and `check_out` handlers do not update the roster assigns directly. Session-level actions (net control, keyword, operation, end) also assign the returned session in the initiating view, while other viewers refresh through the broadcast (e.g. `end_session` reloads the session locally and others get `:session_ended`).

## 7. APRS filter refresh

`McEmcomm.Aprs.Client` is a single, receive-only GenServer started by the application supervisor (skipped in test via `:start_aprs_client`). It keeps one APRS-IS connection for **all** active nets.

- **Inputs** (`Net.aprs_filter_inputs/0`): every default location plus the locations of each active net's operation, and the exact tracked station ids (SSID included) from open check-ins on active nets. With no active net it returns `{[], []}`.
- **Filter** (`Aprs.Filter.build/3`): one `r/lat/lon/km` term per distinct rounded point and one `b/CALL-SSID` budlist term per tracked station, sorted and de-duplicated; empty when there are no points. A warning is logged when the filter exceeds 400 bytes because servers may truncate it.
- **Triggers:** a `{:nets_changed, _}` message schedules a refresh after a 500 ms debounce (a burst such as start plus net-control check-in yields one refresh); a 60 s periodic refresh is a safety net; `init/1` refreshes at boot.
- **Applying it:** empty filter closes the socket and goes `:idle`; an unchanged filter does nothing (or connects if idle); a changed filter is pushed as an in-band `#filter ...` line on a connected socket, **not** by reconnecting; if idle, it connects with the filter in the login line.
- **Resilience:** database errors while building the filter are logged and swallowed so a blip retries on the next refresh instead of crash-looping the supervisor; packet handling errors are likewise caught per line. Connection loss, send failures or 120 s without traffic trigger reconnect with exponential backoff from 1 s up to 60 s (reset on a successful connect).
- **Config:** host/port/call sign/passcode/radius come from `config :mc_emcomm, :aprs`, overridable via start options along with the timers. The passcode `-1` yields a receive-only login.

```mermaid
stateDiagram-v2
    [*] --> idle
    idle --> connecting: filter non-empty
    connecting --> connected: login sent
    connecting --> connecting: connect failed, backoff doubles
    connected --> connected: filter changed, #filter sent
    connected --> connecting: closed, error, or idle timeout
    connected --> idle: filter empty
    connecting --> idle: filter empty
```

The diagram shows the `Aprs.Client` connection status as driven by filter refreshes and socket failures.

## Failure and invariant summary

- No check-in outlives its net (single transaction in `end_session/1`).
- Every write to a net on the air locks the net's row and works from it (`on_air/2`), so nothing joins a net that is ending and two stations cannot take one tactical call sign.
- An ended net is never revived by a late APRS packet (row lock plus `ended_at` guard).
- Keywords are unique among active nets, so a beacon is attributed unambiguously; the same packet may still be applied to several nets if it contains several keywords.
- MCP retries are safe: `add_checkin` through `idempotency_key`, `end_net` and `check_out_station` by being a no-op once ended.
- Only approved members may start a net or hold net control.
- Broadcasts happen after the database write succeeds; failed writes broadcast nothing.

## Extending safely

- A new mutation that changes active nets, their keyword/operation, or open check-ins with APRS tracking should call `notify_nets_changed/2` (or `broadcast_nets_changed/1`) so the APRS filter follows; a change that only affects viewers needs just the per-net broadcast and a matching `handle_info/2` clause in `NetLive.Show`.
- New transports for check-ins (like MCP) should reuse `Net.check_in/2` rather than inserting rows, to inherit member matching, location resolution, tactical call sign handling and idempotency.
- Packet parsing is isolated in `Aprs.Packet`; filter string assembly is pure in `Aprs.Filter`, so both are unit-testable without sockets.

## Tests

Relevant suites: `test/mc_emcomm/net_test.exs` (sessions, check-ins, tactical call signs and nearest stations), `test/mc_emcomm/net_aprs_test.exs` (APRS position rules), `test/mc_emcomm/aprs/{client,filter,packet}_test.exs` (client runs against a fake server, plus pure builders and parser), `test/mc_emcomm_web/live/net_live/aprs_test.exs` and `test/mc_emcomm_web/active_net_test.exs` (LiveView behavior), and `test/mc_emcomm/mcp/net_checkin_tools_test.exs` and `net_session_tools_test.exs` (the connector's net tools).
