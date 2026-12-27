---
type: workflow
title: "Workflow: QR Scan to Attendance"
description: End-to-end trace of a QR scan on /a/:public_id/s through the login requirement, the RecordSighting plug, the SightingLive.Show mount, the SightingClient JS hook, form submit, geofence matching and automatic operation attendance.
tags: [sightings, qr, geofencing, attendance, liveview, workflow]
verified:
  - by: openwiki/0.11.0
    at: 2026-12-27T15:13:20.131Z
sources:
  - id: openwiki-source-7f8fa983a20b0436dbc7c4d8
    resource: repo://assets/js/hooks/sighting_client.js
  - id: openwiki-source-284e686492738056ea4790fc
    resource: repo://lib/mc_emcomm_web/client_ip.ex
  - id: openwiki-source-53790c3b52da7483031fb550
    resource: repo://lib/mc_emcomm_web/live/sighting_live/show.ex
  - id: openwiki-source-787fce8939160df205e10e29
    resource: repo://lib/mc_emcomm_web/plugs/record_sighting.ex
  - id: openwiki-source-c440261b7012131fce595b92
    resource: repo://lib/mc_emcomm_web/router.ex
  - id: openwiki-source-44a1ee6ac714bb94da35c5b8
    resource: repo://lib/mc_emcomm/operations.ex
  - id: openwiki-source-ed000add9b11fc12a00da059
    resource: repo://lib/mc_emcomm/sightings.ex
  - id: openwiki-source-9b18d8cf170ebb0edfb9d94f
    resource: repo://lib/mc_emcomm/sightings/sighting.ex
  - id: openwiki-source-1e58d24aacb4bc9700c42ff0
    resource: repo://test/mc_emcomm_web/plugs/record_sighting_test.exs
  - id: openwiki-source-8b844c12b65cdd4d7c609d9b
    resource: repo://test/mc_emcomm_web/state_invariants_test.exs
  - id: openwiki-source-7bbc4f28fcea57caa3163138
    resource: repo://test/mc_emcomm/sightings_test.exs
generated: { by: "openwiki/0.11.0", at: "2026-12-27T15:13:20.131Z" }
---

# Workflow: QR Scan to Attendance

A QR code on an asset points at `/a/:public_id/s`. The page is behind login, so the scan is recorded against the account that made it; any logged-in account qualifies, approved member or not. A logged-in scan writes one `sightings` row. Three **update points** fill that row in as the visit proceeds. The last of them can also turn the sighting into `operation_attendance` for an approved member. For the concepts behind this, see [Geofencing and Sightings](../concepts/geofencing-and-sightings.md) and [Operations and RSVPs](../concepts/operations-and-rsvps.md). For what is stored and when it is scrubbed, see [Privacy and Retention](../operations/privacy-and-retention.md).

## The three update points

| Point | Trigger | Owner | What is written |
|---|---|---|---|
| 0 | HTTP request, before the LiveView | `McEmcommWeb.Plugs.RecordSighting` → `Sightings.record_visit/2` | Row created from the logged-in user and request metadata |
| 1 | Socket connect, `SightingClient` hook `mounted()` | `SightingLive.Show` `client_env`, `geolocation` and `geolocation_denied` events | Client environment, then geolocation or a denial flag |
| 2 | Form submit | `SightingLive.Show` `submit` event → `Sightings.submit/3` | Submitter fields, member link, geofence match, attendance |

```mermaid
sequenceDiagram
    participant B as Browser
    participant P as RecordSighting plug
    participant L as SightingLive.Show
    participant S as Sightings context
    participant O as Operations context

    B->>P: GET /a/public_id/s (anonymous: redirect to log in, then back)
    P->>S: record_visit (update point 0)
    S-->>P: sighting row
    P-->>L: session holds sighting_id and token
    L->>S: get_for_session on disconnected mount
    L-->>B: HTML with form and hook element
    B->>L: WebSocket connect, mount again
    B->>L: client_env (update point 1a)
    L->>S: record_client_env
    B->>L: geolocation or geolocation_denied (update point 1b)
    L->>S: record_geolocation
    B->>L: submit form (update point 2)
    L->>S: submit
    S->>O: match_location
    O-->>S: nearest location and operation, or nil
    S->>O: record_attendance, only for an approved member
    S-->>L: submitted sighting
    L-->>B: thanks message
```

The diagram shows the three update points in order, from the initial HTTP scan to the attendance write.

## Update point 0: the plug

The route `live "/a/:public_id/s", SightingLive.Show` sits in its own scope. That scope pipes through `[:browser, :sighting]` and belongs to the `:sighting` live session, whose `on_mount` is `UserAuth :require_authenticated` (`lib/mc_emcomm_web/router.ex`). The `:sighting` pipeline runs three plugs in order:

1. `put_noindex_header` sets `x-robots-tag: noindex, nofollow`.
2. `require_authenticated_user` redirects an anonymous visitor to `/users/log-in` and stores the path in `:user_return_to`. Nothing is recorded. After login (including the two-factor challenge) the visitor is sent back to the sighting URL and the scan is recorded then.
3. `RecordSighting` runs on the plain HTTP conn, before the LiveView's disconnected render. A logged-in visit is therefore captured even if the WebSocket never connects.

`RecordSighting.call/2` does the following:

1. It acts only when the path has a `public_id` param and `current_scope` holds a user. Any other conn passes through untouched.
2. If the asset is missing or retired (`active: false`), it writes no row. It also deletes `sighting_id` and `sighting_session_token` from the session. This stops the LiveView falling back to a sighting left over from a previous scan.
3. Otherwise it generates a 24-byte random `session_token` and calls `Sightings.record_visit/2` with the logged-in user. The row stores:
   - `user_id`, set on the struct from that user and never cast from attributes;
   - `remote_ip`, from `McEmcommWeb.ClientIP.from_conn(conn, forwarded_for?: true)`: `cf-connecting-ip` only when the socket peer is loopback (the stage's Cloudflare Tunnel daemon), then the first `x-forwarded-for` entry, then `conn.remote_ip`;
   - `user-agent`, the `sec-ch-ua*` client hints, `accept-language` and `referer`, all stored raw. Nothing parses the user agent and there are no browser, OS or device columns.
4. It stores `sighting_id` and `sighting_session_token` in the plug session. Both the disconnected and the connected LiveView mounts receive that session.

There is no crawler detection by user agent. A crawler has no session, so it stops at the login redirect. An unknown or retired asset still reaches the LiveView, which then flashes an error and redirects to `/`. The plug test asserts that a logged-in scan records a row naming the account, that an anonymous scan is redirected to log in with the return path stored and records nothing, and that a retired asset records nothing.

## Mounting the LiveView

`SightingLive.Show.mount/3` loads the asset by `public_id`. It then calls `Sightings.get_for_session(session["sighting_id"], session["sighting_session_token"], asset.id, current_scope.user)`. That function returns the row only if all of these hold:

- the id is an integer and the token is a binary;
- the row's `asset_id` equals the asset being viewed;
- the row's `user_id` equals the logged-in user;
- the token matches under `Plug.Crypto.secure_compare/2`.

The `asset_id` check stops a session from an earlier scan of a different asset attaching a submission to this one, and the `user_id` check stops one account finishing another's sighting. The outcomes are:

- **Unknown or inactive asset:** flash "That asset couldn't be found." and `push_navigate` to `/`.
- **No matching sighting:** flash asking the visitor to rescan the QR code, then redirect to `/`.
- **Success:** assign the asset, a presigned image URL, the sighting and `submitted`. `submitted` is true when `submitted_at` is already set. The form starts empty and asks for no identity. The page also sets `noindex: true`.

The page renders only the asset image, name, description and the form, plus a hidden `#sighting-client` element carrying `phx-hook="SightingClient"`. It does not render a sighting log, a map or metadata. Those live in the member and admin inventory views. Once `submitted` is true the form is replaced by a "sighting has been recorded" notice.

## Update point 1: the SightingClient hook

`assets/js/hooks/sighting_client.js` runs in `mounted()`, so only when the socket connects. It does two things:

1. **Client environment.** It pushes `client_env` with the timezone, screen width and height, device pixel ratio, languages, `navigator.connection.effectiveType` and a touch flag. The LiveView passes these to `Sightings.record_client_env/2` and adds `connected_at` using the server clock.
2. **Geolocation.** It calls `navigator.geolocation.getCurrentPosition` with `enableHighAccuracy: true` and a 10 second timeout.
   - On success it pushes `geolocation` with `lat`, `lng`, `accuracy`, `altitude`, `heading` and `speed`. The handler builds a `Geo.Point` through `MapHelpers.point/2` and stores it with `located_at`.
   - If the API is missing, the user denies the prompt or the call times out, it pushes `geolocation_denied`. The server then records only `geo_denied: true`.

A geolocation handler updates the socket's `sighting` assign with the returned row. `Sightings.record_geolocation/2` keeps only the first answer, so a sighting is located or denied, not both. The `client_env` handler does not reassign it.

## Update point 2: submit, geofence match, attendance

The form has an optional `note` and a `claimed_responsibility` checkbox. The `submit` event calls `Sightings.submit/3`, passing the logged-in account's member profile as `current_member` (nil when the account has none).

`submit/3` proceeds as follows:

1. **Member link.** The linked member is `current_member` and nothing else. The form asks for no call sign, and a forged `call_sign` param is dropped, so nobody else can be credited. An account with no member profile links no member; the sighting still names the user.
2. **Attribute whitelist.** The form payload comes over the socket and a client can shape it freely. `submit/3` keeps only `note` and `claimed_responsibility`, and adds the server-resolved `submitted_at` and `member_id`. `verified` is never writable here, and no other application code sets it.
3. **Persist, once.** The row is locked (`update_locked/2`) and updated through `Sighting.submit_changeset/2`. A sighting that was already submitted is returned as it is.
4. **Geofence match.** `match_operation/1` runs only if the sighting has a `Geo.Point`. It calls `Operations.match_location(point, submitted_at)`. That query joins `OperationLocation` to `Operation` and keeps operations whose `starts_at..ends_at` window contains the submit time. It requires `ST_DWithin(location.point, point, geofence_radius_m)`, orders by `ST_Distance` and takes one row. The result is the nearest location of a currently running operation, or `nil`. `Sighting.match_changeset/3` stores the link. If the visitor denied location, no operation is matched.
5. **Attendance.** `record_attendance/1` fires only if an operation was matched and the linked member has `status: :approved`. It calls `Operations.record_attendance(operation_id, member.id, :asset_checkin, sighting_id: ..., recorded_at: submitted_at)`. The insert uses `on_conflict: :nothing` on `[:operation_id, :member_id]`. Repeated check-ins, or an earlier manual or admin record, never duplicate or overwrite attendance.

   The approval check for `:asset_checkin` is the caller's job: `Sightings` makes it, and `Operations.record_attendance/4` does not repeat it. Only the `:admin` source, an administrator recording somebody else, is checked inside `Operations`, which returns `{:error, :not_approved}` for an unapproved member. For every source, `Operations` also refuses with `{:error, :not_started}` before the operation's window opens; a geofence match already implies the window was open at submit time.

**A location that arrives after the form** is handled too: `record_geolocation/2` locks the same row, stores the point, and runs steps 4 and 5 itself, still as of `submitted_at`. Whichever half comes second does the matching.

On success the LiveView sets `submitted: true`. On a changeset error it re-renders the form with the errors.

Attendance is therefore gated by three conditions: a logged-in account whose own member profile is approved, a captured location, and an operation running at that place and time. Missing any one of them still leaves a recorded sighting, just without attendance.

## Failure and edge behaviour

- **WebSocket never connects:** the visit row from point 0 still exists, with no client environment or location.
- **Geolocation denied or unsupported:** `geo_denied` is set, no point is stored, and submit produces no operation link or attendance.
- **Anonymous scan:** redirected to log in; nothing is recorded until the visitor returns logged in.
- **Invalid session:** any mismatch of id, token, asset or account sends the visitor home with a rescan message.
- **Re-visit after submit:** a fresh scan creates a new sighting and a new token. A LiveView reconnect with the same session reuses the existing row and shows the submitted state.
- **Retention:** `Sightings.scrub_before/1` nulls raw telemetry (IP, UA, client hints, point, accuracy and so on) and sets `scrubbed_at`. It keeps submission fields, so attendance links survive. See [Privacy and Retention](../operations/privacy-and-retention.md).
- **Visibility:** `list_for_asset_member_view/1` selects only the submission fields, plus the submitter's email and call sign while that member is approved. Identity (including the visiting account, shown to admins as "Seen by"), client-environment and geolocation columns are admin-only, enforced at the query layer.

## Changing this flow

- A new field captured at point 0 or 1 needs three changes: a column and cast list in `Sighting`, the matching changeset, and the plug or hook that supplies it. Consider whether the retention scrub must null it too.
- A new submitter-editable field must be added to `@submitter_fields` in `Sightings` and to the `submit_changeset/2` cast list. Fields not in that whitelist are dropped.
- Matching rules (time window, radius, tie-breaking) live only in `Operations.match_location/2`.
- Keep `require_authenticated_user` ahead of `RecordSighting` in the `:sighting` pipeline, and the pipeline ahead of the live route. The plug pattern-matches on a logged-in user, and the session handoff depends on it running first.

## Tests worth running

- `test/mc_emcomm_web/plugs/record_sighting_test.exs`: a logged-in scan records a row naming the account, an anonymous scan records nothing and is sent to log in, and a retired asset records nothing.
- `test/mc_emcomm_web/live/sighting_live/show_test.exs`: sends an anonymous visitor to log in, renders only image, name and form, asks for no call sign or other identity, redirects for an unknown asset, runs the full three-point flow, shows that a forged call sign credits nobody, and records a geolocation denial.
- `test/mc_emcomm/sightings_test.exs`: the visiting `user_id`, member linking, geofence attendance with `source: :asset_checkin`, no attendance without a match, the submitter-field whitelist, the member-view projection, `get_for_session/4` and the retention scrub.
