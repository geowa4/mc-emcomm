---
type: concept
title: Asset Inventory, QR Sightings and Geofence Attendance
description: How a QR scan of an inventory asset becomes a sighting row across three update points, how crawlers and sessions are handled, how member and admin views differ at the query layer, how PostGIS geofence matching turns a sighting into operation attendance, and how raw telemetry is scrubbed.
tags: [sightings, assets, qr, geofence, postgis, attendance, retention, privacy]
verified:
  - by: openwiki/0.9.0
    at: 2026-11-29T19:27:26.390Z
sources:
  - id: openwiki-source-623d21656e31ebf3d3869697
    resource: repo://config/runtime.exs
  - id: openwiki-source-23b10bb375ab1f820f00d366
    resource: repo://lib/mc_emcomm_web/live/inventory_live/show.ex
  - id: openwiki-source-53790c3b52da7483031fb550
    resource: repo://lib/mc_emcomm_web/live/sighting_live/show.ex
  - id: openwiki-source-787fce8939160df205e10e29
    resource: repo://lib/mc_emcomm_web/plugs/record_sighting.ex
  - id: openwiki-source-c440261b7012131fce595b92
    resource: repo://lib/mc_emcomm_web/router.ex
  - id: openwiki-source-8db048b7a0a03f19039a1932
    resource: repo://lib/mc_emcomm/application.ex
  - id: openwiki-source-32dfebeb6245a43c15c29263
    resource: repo://lib/mc_emcomm/assets.ex
  - id: openwiki-source-44a1ee6ac714bb94da35c5b8
    resource: repo://lib/mc_emcomm/operations.ex
  - id: openwiki-source-954495f7a92f7ea3e08d6185
    resource: repo://lib/mc_emcomm/retention_scrubber.ex
  - id: openwiki-source-ed000add9b11fc12a00da059
    resource: repo://lib/mc_emcomm/sightings.ex
  - id: openwiki-source-9b18d8cf170ebb0edfb9d94f
    resource: repo://lib/mc_emcomm/sightings/sighting.ex
  - id: openwiki-source-7bbc4f28fcea57caa3163138
    resource: repo://test/mc_emcomm/sightings_test.exs
generated: { by: "openwiki/0.9.0", at: "2026-11-29T19:27:26.390Z" }
---

# Asset Inventory, QR Sightings and Geofence Attendance

Every inventory asset carries a short public id that is printed in a QR code. Scanning it opens a public page (`/a/:public_id/s`) that records a **sighting**: a row in `sightings` built up in stages as more is learned about the visitor. If the submitter is an approved member and was physically inside an active operation's geofence, the submission also records **operation attendance**.

The end-to-end user flow is described in [QR Sighting Flow](../workflows/qr-sighting-flow.md). The map rendering and JS hooks are covered in [Maps and Client Hooks](../architecture/maps-and-client-hooks.md), operations in [Operations and RSVPs](operations-and-rsvps.md), and the retention policy in [Privacy and Retention](../operations/privacy-and-retention.md). This page covers the domain logic in `McEmcomm.Assets`, `McEmcomm.Sightings`, `McEmcomm.Operations.match_location/2` and `McEmcomm.RetentionScrubber`.

## Assets and public ids

`McEmcomm.Assets` owns inventory assets. `create_asset/1` generates a six-character `public_id` from the Crockford base32 alphabet (no `I`, `L`, `O`, `U`) unless the caller supplies one. It retries on collision up to 10 times and then raises. `get_asset_by_public_id/1` upcases its argument, so lowercase URLs still resolve. An asset has an `active` flag. Retired (inactive) assets stop producing sightings, as described below.

## The three update points

The sighting row is written incrementally so that a visit is captured even if the visitor never loads JavaScript or never submits the form.

```mermaid
sequenceDiagram
    participant B as Browser
    participant P as RecordSighting plug
    participant L as SightingLive.Show
    participant S as Sightings
    participant O as Operations
    B->>P: GET /a/ID/s
    P->>S: record_visit (point 0)
    P-->>B: session holds sighting id and token
    B->>L: socket connects
    L->>S: record_client_env (point 1)
    L->>S: record_geolocation (point 1)
    B->>L: submit form
    L->>S: submit (point 2)
    S->>O: match_location
    S->>O: record_attendance
```

Caption: the plug creates the row at HTTP time; the LiveView enriches it over the socket and finalizes it on form submit.

| Point | Trigger | Writer | Data |
|---|---|---|---|
| 0 | HTTP request, before the LiveView plug | `McEmcommWeb.Plugs.RecordSighting` → `Sightings.record_visit/1` | `asset_id`, `session_token`, `visited_at`, remote IP, `fly-region`, user-agent, client-hint headers, `accept-language`, `referer`, plus browser/OS/device parsed from the user agent |
| 1a | Socket connect (`client_env` event from the `SightingClient` hook) | `Sightings.record_client_env/2` | `connected_at`, timezone, screen size, pixel ratio, languages, connection type, touch |
| 1b | Browser Geolocation prompt resolves (`geolocation` or `geolocation_denied`) | `Sightings.record_geolocation/2` | `point` (PostGIS geometry), accuracy, altitude, heading, speed, `located_at`; or `geo_denied: true` with no point |
| 2 | Form submit | `Sightings.submit/3` | `call_sign`, `note`, `claimed_responsibility`, `submitted_at`, plus server-resolved `member_id`, `operation_id`, `operation_location_id` |

Each point has its own changeset in `McEmcomm.Sightings.Sighting` (`visit_changeset`, `client_env_changeset`, `geolocation_changeset`, `submit_changeset`), each casting only its own field group. Point 0 requires `asset_id`, `session_token` and `visited_at`.

### Point 0: the plug, crawlers and session binding

The `:record_sighting` router pipeline runs `put_noindex_header` (an `x-robots-tag: noindex, nofollow` response header) and then `RecordSighting` for the sighting route only. The plug reads the client IP from `fly-client-ip`, then the first `x-forwarded-for` entry, then `conn.remote_ip`.

The plug writes **no row** and drops any sighting left in the session in three cases:

- the user agent looks like a crawler, indexer or link-preview fetcher;
- the `public_id` matches no asset;
- the asset is inactive.

Crawler detection (`Sightings.crawler_user_agent?/1`) is a case-insensitive regex (`bot|crawl|spider|slurp|fetch|preview|scan|facebookexternalhit`) OR'd with `UAInspector.bot?/1`. The regex is a fallback for when the UAInspector database has not been downloaded (`mix ua_inspector.download`). In that state, user-agent parsing leaves the browser, OS and device columns `nil` rather than failing. A request with no user-agent header is not treated as a crawler. Because a crawl would otherwise create a phantom sighting, the defence is layered: the `noindex` header, `robots.txt`, a `noindex` assign on the LiveView, and this plug filter.

For a real visitor the plug generates a 24-byte random URL-safe `session_token`, stores the row, and puts `:sighting_id` and `:sighting_session_token` into the plug session. Both the disconnected and connected LiveView mounts receive that session.

`SightingLive.Show.mount/3` does not trust the session blindly. It calls `Sightings.get_for_session(id, token, asset_id)`, which returns the row only if:

1. the id exists and its `asset_id` equals the asset in the URL, and
2. the stored token matches via `Plug.Crypto.secure_compare/2`.

The asset check stops a session left over from scanning asset A from attaching a submission to asset B. A missing or inactive asset redirects home with "That asset couldn't be found."; a missing sighting redirects home asking the visitor to rescan.

### Point 1: client environment and geolocation

`SightingLive.Show` handles the hook's events. The `geolocation` event builds the point through `MapHelpers.point/2`, and a denial stores only `geo_denied: true`. Geolocation is therefore optional: a denied or absent point simply means no geofence match later.

### Point 2: submit, member linking and attendance

`Sightings.submit/3`:

1. **Allow-lists the payload.** The form payload is client-shaped over the socket, so only `call_sign`, `note` and `claimed_responsibility` are taken. `verified`, `member_id`, `operation_id` and `operation_location_id` cannot be supplied by the submitter. Tests assert a submitter cannot self-verify or choose the member, operation or location.
2. **Links a member.** It uses the logged-in `current_member` if there is one, ignoring any mismatched typed call sign. Otherwise it normalizes the call sign (trim, upcase) and looks up an **approved** member with that call sign. An unrecognized call sign leaves `member_id` nil but the sighting is still recorded. The submit changeset also trims and upcases `call_sign`.
3. **Geofence-matches** (see below) only when the sighting captured a point.
4. **Updates the row** with `submitted_at` and the resolved ids.
5. **Records attendance** only if the update succeeded, the matched member has status `:approved`, and an operation was matched.

Attendance goes through `Operations.record_attendance/4` with `source: :asset_checkin`, the `sighting_id`, and `recorded_at` equal to the sighting's `submitted_at`. The insert uses `on_conflict: :nothing` on `[:operation_id, :member_id]`, so a member has at most one attendance record per operation and repeat scans are harmless. A geofence match with no resolvable approved member records the operation link on the sighting but no attendance.

After a successful submit the page renders a thank-you state and hides the form. A changeset error re-renders the form.

## Geofence matching

`Operations.match_location(point, at)` is the PostGIS step. It joins `OperationLocation` to `Operation` and requires:

- the operation window to contain `at` (`starts_at <= at <= ends_at`);
- `ST_DWithin(location.point, sighting_point, location.geofence_radius_m)`, so each location carries its own radius.

Results are ordered by `ST_Distance` ascending with `limit 1`, so the **nearest** qualifying location wins when geofences overlap. It returns `{operation_location, operation}` or `nil`. `at` is the submit time (`DateTime.utc_now()`), not the visit time, so the sighting must be submitted while the operation is running.

## Member versus admin projections

Admin-only data (identity and visit, client environment, geolocation) is excluded **in the query**, not merely hidden by templates, so it never reaches a member's socket.

- `Sightings.list_for_asset_member_view/1` uses `select(^@member_view_fields)` with a fixed list: `id, asset_id, submitted_at, call_sign, member_id, claimed_responsibility, note, verified, operation_id, operation_location_id, inserted_at, updated_at`. It returns only submitted sightings (`submitted_at` not null), newest submission first. Unselected struct fields come back as `nil`, which the tests assert for `remote_ip`, `user_agent`, `session_token`, `timezone`, `point` and `visited_at`.
- `Sightings.list_for_asset_admin_view/1` returns full structs for all visits, including unsubmitted ones, ordered by `visited_at` descending.

`InventoryLive.Show` (`/app/inventory/:public_id`) picks the projection by `Scope.admin?/1`. Admins additionally get a sighting map and extra table columns (visited time, IP, browser). The map data comes from `Sightings.list_located_for_asset/2`, which returns only sightings with a point, newest first, with mutually exclusive `limit: n` or `since: date` options. `last_seen_on/1` gives the UTC date of the latest located sighting, and the map defaults to that day for admins. Members get `"[]"` as marker JSON.

Caveat for maintainers: the `filter_map` event handler in `InventoryLive.Show` has no admin check of its own. It is safe today only because the map markup is rendered under `:if={@admin?}`. If you add map data for members, guard the query rather than the template. The public sighting page itself deliberately shows only the asset image, name and the form, with no log, map or metadata.

`Sightings.verify/2` is the only writer of the `verified` flag and is described as admin-only. It does not check the caller itself, so authorization is the calling layer's job.

## Retention scrub

`McEmcomm.RetentionScrubber` is a supervised `GenServer` that sends itself `:scrub` every hour (`Process.send_after`), deliberately not using Oban or another job framework. It is started from `McEmcomm.Application` unless `:start_retention_scrubber` is false (test config disables it so the scrub does not race the SQL sandbox). Each run reads `:sighting_raw_retention_days` (environment variable `MC_EMCOMM_SIGHTING_RAW_RETENTION_DAYS`, default 90 in `config/runtime.exs`), computes a cutoff, and calls `Sightings.scrub_before/1`.

`scrub_before/1` selects sightings with `visited_at < cutoff` and `scrubbed_at` null, and applies `Sighting.scrub_changeset/1` to each. That nulls these columns and stamps `scrubbed_at`:

- `remote_ip`, `user_agent`, `sec_ch_ua`, `sec_ch_ua_platform`, `sec_ch_ua_mobile`, `accept_language`, `referer`
- `point`, `accuracy`, `altitude`, `heading`, `speed`

Submission fields (`call_sign`, `note`, `claimed_responsibility`, member and operation links, `verified`) survive, as do the parsed aggregate columns (browser, OS, device type) and the client-environment columns, which the scrub does not touch. Scrubbing is idempotent because already-scrubbed rows are skipped. Scrubbing the point means a scrubbed sighting drops off the admin map and out of `last_seen_on/1`, since both filter on a non-null point. The attendance record already derived from the geofence remains.

## Tests worth reading

`test/mc_emcomm/sightings_test.exs` covers the contract:

- per-point recording, including UA parsing and the grant and deny geolocation paths;
- call-sign auto-link, current-member precedence, and rejection of submitter-supplied `verified`, `member_id` and `operation_id`;
- geofence match producing `asset_checkin` attendance with the `sighting_id`, and no attendance when there is no match;
- member versus admin projection field exposure;
- located-sighting filters and `last_seen_on/1`;
- `scrub_before/1` retaining submission fields while clearing raw telemetry;
- `get_for_session/3` rejecting wrong asset, wrong token, and nil id or token.
