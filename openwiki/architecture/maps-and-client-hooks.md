---
type: architecture
title: Maps and Client-Side Hooks
description: How Leaflet maps (static_map markers and GPX route lines, map_picker), MapHelpers payload and coordinate validation, JS and colocated LiveView hooks, the OSM tile and CSP policy, and keyboard/screen-reader coordinate-form equivalents fit together.
tags: [maps, leaflet, liveview-hooks, accessibility, osm, csp, geolocation]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-31T20:05:15.603Z
sources:
  - id: openwiki-source-01eba2bb730584b725b997f1
    resource: repo://assets/css/app.css
  - id: openwiki-source-ab078b5237705217b2fcc1d5
    resource: repo://assets/js/app.js
  - id: openwiki-source-150f5a19af236ea23610250b
    resource: repo://assets/js/hooks/index.js
  - id: openwiki-source-3087b38fd88ba535db49bcc0
    resource: repo://assets/js/hooks/leaflet_map.js
  - id: openwiki-source-d336686f220456a67d4813ae
    resource: repo://assets/js/hooks/leaflet_picker.js
  - id: openwiki-source-dae483cdf7ff51e5552895ba
    resource: repo://assets/js/hooks/leaflet.js
  - id: openwiki-source-7f8fa983a20b0436dbc7c4d8
    resource: repo://assets/js/hooks/sighting_client.js
  - id: openwiki-source-6b7f56f17c0971741426319c
    resource: repo://assets/js/uploaders.js
  - id: openwiki-source-623d21656e31ebf3d3869697
    resource: repo://config/runtime.exs
  - id: openwiki-source-073a7eefa800428e6a03ce46
    resource: repo://lib/mc_emcomm_web/components/map_components.ex
  - id: openwiki-source-725d61bf3e3a7d594e3623e1
    resource: repo://lib/mc_emcomm_web/live/admin_live/default_location_index.ex
  - id: openwiki-source-69480306046e3db56bbb216f
    resource: repo://lib/mc_emcomm_web/live/admin_live/operation_index.ex
  - id: openwiki-source-6c807b7445ae55b273b9ad67
    resource: repo://lib/mc_emcomm_web/live/admin_live/position_index.ex
  - id: openwiki-source-c17e2f61ed4db0e55e6e1c89
    resource: repo://lib/mc_emcomm_web/live/app_live/directory.ex
  - id: openwiki-source-c9827791916554caceac2b93
    resource: repo://lib/mc_emcomm_web/live/app_live/profile.ex
  - id: openwiki-source-23b10bb375ab1f820f00d366
    resource: repo://lib/mc_emcomm_web/live/inventory_live/show.ex
  - id: openwiki-source-5072876b4fb64b20f7a51c19
    resource: repo://lib/mc_emcomm_web/live/map_helpers.ex
  - id: openwiki-source-112ae89c7ab640ca9e77d8c0
    resource: repo://lib/mc_emcomm_web/live/net_live/show.ex
  - id: openwiki-source-0f243c1a2a57ae93a8bc63fe
    resource: repo://lib/mc_emcomm_web/live/operation_live/show.ex
  - id: openwiki-source-706206d58d011499603c3c9a
    resource: repo://lib/mc_emcomm_web/live/public_live/calendar.ex
  - id: openwiki-source-53790c3b52da7483031fb550
    resource: repo://lib/mc_emcomm_web/live/sighting_live/show.ex
  - id: openwiki-source-abcd2dbcc077255d582ffb87
    resource: repo://lib/mc_emcomm_web/plugs/content_security_policy.ex
  - id: openwiki-source-c193d40a6466211099cf8338
    resource: repo://SPEC.md
  - id: openwiki-source-506c69849b3d615820f7379c
    resource: repo://test/mc_emcomm_web/live/app_live/profile_test.exs
  - id: openwiki-source-d968407bafd60b03233b2feb
    resource: repo://test/mc_emcomm_web/plugs/content_security_policy_test.exs
generated: { by: "claude-code", at: "2026-12-31T20:05:15.603Z" }
---

# Maps and Client-Side Hooks

The app draws maps with Leaflet 1.9.4, driven by small Phoenix LiveView JS hooks. The server owns all state and validation. The browser only renders markers and reports clicks, drags, or browser-API readings back as LiveView events. This page covers the map components, the hook contract, the coordinate round trip, tile and CSP policy, and the other client hooks (`SightingClient` and the colocated ones). For routing and the LiveView surrounding these pages see [Web Layer and Routing](web-layer-and-routing.md). For how sighting coordinates are used see [Geofencing and Sightings](../concepts/geofencing-and-sightings.md). For the net roster map see [Net Logging and APRS](../workflows/net-logging-and-aprs.md).

## Building blocks

| Piece | Role |
|---|---|
| `McEmcommWeb.MapComponents` (`lib/mc_emcomm_web/components/map_components.ex`) | Function components `static_map/1` and `map_picker/1` that emit the hook-bearing DOM. |
| `McEmcommWeb.MapHelpers` (`lib/mc_emcomm_web/live/map_helpers.ex`) | Server helpers: tile URL, `%Geo.Point{}` construction, coordinate parsing, `picker:set_point` push, marker JSON encoding, and route color pairing and JSON encoding (`colored_routes/1`, `routes_json/1`). |
| `assets/js/hooks/leaflet_map.js` (`LeafletMap`) | Read-only renderer for markers, geofence radius circles and GPX route polylines. |
| `assets/js/hooks/leaflet_picker.js` (`LeafletPicker`) | Single draggable pin plus click-to-place. |
| `assets/js/hooks/leaflet.js` | Wrapper that imports vendored Leaflet and pins the marker icon path. |
| `assets/js/hooks/sighting_client.js` (`SightingClient`) | Reports client environment and Geolocation for sighting pages. |
| `assets/js/app.js` | Creates the `LiveSocket` and registers all hooks. |

### Vendored Leaflet, no npm

Leaflet is vendored in `assets/vendor/leaflet` (JS, CSS, marker images) and bundled by esbuild. There is no npm or Node dependency for it. `assets/css/app.css` imports `../vendor/leaflet/leaflet.css`, and `.map-canvas` gives each map a fixed 20rem height. `leaflet.js` re-exports Leaflet after setting `L.Icon.Default.imagePath = "/images/leaflet/"`. Leaflet otherwise guesses the marker image URL from CSS and expects a name ending in `marker-icon.png`. In production `mix phx.digest` renames that file, so without the pin every marker would render as a broken image. The undigested copies under `priv/static/images/leaflet/` are what the pin points at.

## Hook registration

`assets/js/app.js` builds the socket with `hooks: {...colocatedHooks, ...Hooks}`.

- `Hooks` comes from `assets/js/hooks/index.js` and holds the named, globally registered hooks: `LeafletPicker`, `LeafletMap`, `Modal`, `SightingClient`, `ThemeToggle`. Templates reference them with `phx-hook="Name"`.
- `colocatedHooks` come from `phoenix-colocated/mc_emcomm`. These are hooks written inline in a LiveView template as `<script :type={Phoenix.LiveView.ColocatedHook} name=".Name">` and referenced as `phx-hook=".Name"`. The repo has three: `.ResetOnSave` (net check-in form, `NetLive.Show`), `.SortableRows` (admin positions table, `AdminLive.PositionIndex`) and `.CopyIcs` (calendar page, `PublicLive.Calendar`).
- The spread order means a global hook would win on a name collision, but colocated names carry a leading dot, so they do not collide.

The non-map global hooks are small:

- `Modal` opens a `<dialog>` with `showModal()` on mount, so the browser traps focus and closes it on Escape. Any close or cancel pushes the LiveView event named in `data-on-close` (guarded so the server hears it once), and on destroy focus returns to the element that opened it.
- `ThemeToggle` mirrors the current theme choice (kept in `localStorage` and on `<html>`) onto the toggle buttons as `aria-pressed`, listening for `phx:set-theme` and `storage`.

Other `app.js` behavior that affects client code:

- The LiveSocket sends `_csrf_token` and `tz_offset_minutes` as connect params. It deliberately sets no `longPollFallbackMs`, because the endpoint disables long polling. A fallback would make a failed WebSocket switch permanently to a transport that 404s.
- It also passes `uploaders` from `assets/js/uploaders.js`. The `S3` uploader implements LiveView's `external:` upload contract: it POSTs each entry straight to the presigned URL and fields in `entry.meta` with `XMLHttpRequest`, reports progress to the entry (below 100% while in flight, 100 on a 2xx response), and calls `entry.error()` otherwise. Server-side, the upload pages (documents, inventory, operations, profile) set `uploader: "S3"` in the entry meta. See [Storage and Uploads](storage-and-uploads.md).
- A `dom.onBeforeElUpdated` callback keeps two pieces of browser-only state across patches. First, it re-adds the `open` attribute to a `<dialog>` that the `Modal` hook opened with `showModal()`. The server never renders that attribute, so without this the next patch would strip it and close the dialog. Second, for `<input type="file">` it keeps the selected files while the server still has an upload entry for them (`data-phx-active-refs`), and empties LiveView's pending copy when a failed upload has cleared the input, because a script may not write a file name into an input and trying aborts the patch.
- Header `<details class="dropdown">` menus get global Escape, outside-click and focus-out closing behavior.
- A window `mc:print` listener calls `window.print()` for the print buttons on the ICS 205 and 217A pages, because the CSP forbids inline handlers (see [Frequencies and Radio Plans](../concepts/frequencies-and-radio-plans.md)).
- A `topbar` progress bar shows on `phx:page-loading-start` and hides on `phx:page-loading-stop`. `window.liveSocket` is exposed for console debugging.

## `static_map`: read-only marker map

`static_map/1` renders a `div` with `phx-hook="LeafletMap"`, `phx-update="ignore"`, `role="region"`, a required `aria-label`, `data-markers` (JSON, required), `data-routes` (JSON, default `"[]"`) and optional `data-tile-url`. The module doc expects the page to list the same places and routes in text nearby. Examples are the directory's coordinate list under `#directory-map`, the net roster beside `#net-map`, and the operation page's locations and routes lists beside `#operation-map`.

`LeafletMap` mounts a Leaflet map on the element, adds the tile layer, and keeps everything it draws in a `layerGroup`. `render()` runs on `mounted` and on `updated`. It clears the group, parses `data-markers` (an array of `{lat, lng, title, radius_m}`) and `data-routes` (an array of `{name, color, lines}`, each line a list of `[lat, lng]` pairs), and draws in this order:

- one polyline per route (weight 4, opacity 0.85, in the route's color) with a popup of the route name, drawn first so markers and circles sit on top; see [GPX Routes](../concepts/gpx-routes.md) for how routes are parsed and stored;
- one marker per item, with `alt` set to the title (default "Marker") and a popup when a title is present;
- an orange circle of `radius_m` meters when a radius is given (operation geofences);
- a view fit to the combined bounds of all route points and markers with 24px padding, or zoom 15 when there is exactly one point.

Popups are built as DOM text nodes (`popupText`), never HTML strings, because titles and route names come from member-entered text and uploaded GPX files. With no markers or routes it centers on a hard-coded default (43.1566, -77.6088, the Monroe County / Rochester, NY area) at zoom 10. `destroyed()` removes the map.

Because the element is `phx-update="ignore"`, LiveView does not re-render its children. The hook redraws from the refreshed `data-markers` attribute. The server therefore updates the map by reassigning the JSON strings. The design assumes that LiveView still merges the changed `data-` attributes and fires `updated()` for ignored elements.

Callers (all pass `tile_url: MapHelpers.tile_url()` into assigns):

- `OperationLive.Show`: `#operation-map` with location markers plus geofence radius and, via `routes_json`, the operation's GPX routes. The map renders when the operation has locations or routes. Beside it, the Routes list uses `MapHelpers.colored_routes/1`, so each route name and length appears in text next to a swatch of its map color.
- `InventoryLive.Show`: asset sighting map with a "since" filter (markers only).
- `NetLive.Show`: `#net-map` (markers only, no routes).
- `AppLive.Directory`: member home locations.

The net map shows only open check-ins while the net is live, and every check-in after it ends. Markers are de-duplicated by `{call_sign, coordinates}` and titled with the station label (tactical call sign leading, then call sign) plus the location name (see `assign_markers/1`). When a "Nearest to" target is chosen, an extra marker titled "Nearest to: <name>" is appended to the same payload. See [Net Logger](../concepts/net-logger.md).

### Marker and route payloads

`MapHelpers.markers_json/1` takes a list of maps with `:point`, and optionally `:title` and `:radius_m`. It drops items whose `:point` is not a `%Geo.Point{}`, so entries with unknown location never reach the browser. It then encodes `{lat, lng, title, radius_m}` with Jason. Note PostGIS/Geo stores `{lng, lat}` order in `coordinates`. `MapHelpers.lat/1` and `lng/1` unpack that and return `nil` for a non-point.

`MapHelpers.routes_json/1` takes `OperationRoute` structs and encodes `{name, color, lines}`. `colored_routes/1` zips routes with a cycling six-color Okabe-Ito palette (`#0072B2`, `#D55E00`, `#009E73`, `#CC79A7`, `#E69F00`, `#56B4E9`), chosen to remain distinguishable under common color-vision deficiencies. The same pairing drives both the map and the text list, so color is never the only cue. `lines` come from a `%Geo.MultiLineString{}` path; each `{lng, lat}` coordinate is flipped to `[lat, lng]` and rounded to 5 decimals (about a meter). Any other path value yields no lines. `distance_label/1` formats meters as miles (for example `"24.9 mi"`) for the route and nearest-station lists.

## `map_picker`: single point selection

`map_picker/1` renders three things:

1. An instructions paragraph `#<id>-instructions`.
2. A `div` with `phx-hook="LeafletPicker"`, `phx-update="ignore"`, `role="application"`, `aria-label`, `aria-describedby` pointing at the instructions, and `data-lat`, `data-lng`, `data-tile-url`.
3. A coordinate form `#<id>-coordinates` with number inputs for latitude (`min=-90`, `max=90`) and longitude (`min=-180`, `max=180`), both `step="any"` and `required`, and a "Drop pin" submit button. The two inputs and the button share one row. The form submits the event named by `on_submit` (default `"set_point"`).

### Keyboard and screen-reader equivalents

A Leaflet map is a pointer widget. The coordinate form is the accessible alternative for keyboard and screen-reader users, and it does the same job as clicking. It is a normal labelled form, and the form has its own accessible name `"<label>: coordinates"`. The map is exposed as an application region with a description. The default instruction text is "Click the map to drop a pin, or enter the coordinates below." Pages can override it. `static_map` gets the same treatment through `role="region"`, the `aria-label`, and the expectation of a textual list nearby. `operation_index` also adds an `aria-live="polite"` line `#location-pending-point` that announces the pending point. Markers carry `alt` text, "Selected location" for the picker pin.

A profile test asserts the picker has `role='application'` with an `aria-label`, and that submitting `#qth-map-coordinates` persists the point.

### Coordinate round trip

```mermaid
sequenceDiagram
    participant U as User
    participant H as LeafletPicker hook
    participant LV as LiveView
    participant MH as MapHelpers
    U->>H: click map or drag pin
    H->>LV: point_selected with float lat and lng
    U->>LV: submit coordinate form with string lat and lng
    LV->>MH: parse_coordinates
    MH-->>LV: ok Geo.Point or error
    LV->>MH: push_point on success
    MH-->>H: picker:set_point with id, lat, lng
    H->>H: move marker and recenter
```

Caption: both input paths converge on server state, and the server moves the pin back with `picker:set_point`.

- **Click or drag.** `LeafletPicker` places or moves the single draggable marker and calls `pushEventTo(this.el, "point_selected", {lat, lng})`, targeting the hook element's own LiveView or component. Initial position comes from `data-lat` and `data-lng`, falling back to the default center when either is missing or NaN. Zoom is 13 with an initial point and 10 otherwise.
- **Typed form.** The form posts string values. `MapHelpers.parse_coordinates/1` returns `{:ok, %Geo.Point{srid: 4326}}` only when both `lat` and `lng` are present and sit within -90..90 and -180..180. Strings must parse completely as floats (`Float.parse` with an empty remainder, after trimming); numbers are accepted as-is, which is how a map click arrives. Anything else, including a missing key, partial parse such as `"43.1abc"` or out-of-range values, returns `:error`. The LiveViews respond with `put_flash(:error, MapHelpers.invalid_coordinates_message())`. This validation is server-side, so HTML `min`/`max` attributes are only a convenience.
- **Pin follows.** After handling either path, the LiveView calls `MapHelpers.push_point(socket, map_id, point)`, a `push_event("picker:set_point", %{id, lat, lng})`. The hook's handler ignores events whose `id` is set and differs from its element id, so several pickers on one page do not interfere. Otherwise it moves the marker and sets the view to at least zoom 13.

Point construction is `%Geo.Point{coordinates: {lng, lat}, srid: 4326}`, the longitude-first SRID 4326 form used for stored points.

Current pickers and their events:

| Page | Map id | Click handling | Typed handling |
|---|---|---|---|
| Member profile (QTH) | `qth-map` | `point_selected` delegates to `set_qth_point`, which parses the point and saves it immediately via `save_qth_point/2`, keeping other unsaved form input. Accepting the location proposed by a license sync also saves a point (see [Call-Sign License Lookup](../integrations/call-sign-lookup.md)) | `set_qth_point` |
| Admin operation locations | `location-map` | `point_selected` stores `pending_point` until "add location" | `set_point` |
| Admin default locations | `default-location-map` | `point_selected` stores `pending_point` until the form is saved | `set_point` |
| Net console "Nearest to" (only while "Point on map…" is chosen) | `nearest-map` | `point_selected` delegates to `nearest_set_point`, which parses the point and calls `set_nearest_point/2` immediately | `nearest_set_point` |

Since each page chooses its own submit event, new picker pages must handle both `point_selected` and their `on_submit` event, and call `push_point/3` with the same DOM id as the component.

## Tile policy, configuration and CSP

- `MC_EMCOMM_MAP_TILE_URL` defaults to `https://tile.openstreetmap.org/{z}/{x}/{y}.png` in `config/runtime.exs` and is exposed as `:mc_emcomm, :map_tile_url`. `MapHelpers.tile_url/0` reads it and LiveViews pass it down as `tile_url`. Both hooks use `data-tile-url` and fall back to the same OSM URL if it is absent. Tiles use `maxZoom: 19` and the attribution "© OpenStreetMap contributors".
- Both maps open on the same Monroe County default view (43.1566, -77.6088, zoom 10) when there is nothing to show.
- SPEC §12 requires compliance with the OSM Tile Usage Policy: identifying User-Agent, visible attribution, and never bulk-downloading or offline-caching tiles. The hooks implement the attribution; the browser fetches tiles directly, so the User-Agent is the browser's own. Nominatim geocoding is documented as unused, so nothing queries it. Map click and typed coordinates are the primary input.
- `McEmcommWeb.Plugs.ContentSecurityPolicy` builds the policy per request and adds the tile origin (scheme, host, non-default port, taken from the configured URL) to `img-src`. A changed tile server needs no code change, but the origin must be absolute for the CSP to include it. `style-src` keeps `'unsafe-inline'` because Leaflet writes style attributes. `script-src` is nonce-only. A test in `test/mc_emcomm_web/plugs/content_security_policy_test.exs` checks the tile host appears in the policy.

## `SightingClient` and other hooks

`SightingClient` is mounted on the sighting page, which requires login (`<div id="sighting-client" phx-hook="SightingClient" class="hidden">` in `SightingLive.Show`). It runs once on mount and pushes:

1. `client_env`: timezone, screen size, device pixel ratio, languages, connection type, touch support. The server stores it via `Sightings.record_client_env/2`, stamping `connected_at` itself.
2. Geolocation: when `navigator.geolocation` is missing or the request fails or is refused, it pushes `geolocation_denied`. Otherwise it pushes `geolocation` with lat, lng, accuracy, altitude, heading and speed. It requests `enableHighAccuracy: true` with a 10 s timeout.

The LiveView handles these with `Sightings.record_geolocation/2`, building the point with `MapHelpers.point/2` and setting `geo_denied: true` on denial. This is the only place where the browser supplies a location without user interaction with a map, and it needs the user's permission prompt. The sighting form itself works without it, so denial is a recorded outcome, not an error. See [Geofencing and Sightings](../concepts/geofencing-and-sightings.md) for how the point is matched to operations.

Colocated hooks follow the same event pattern. `.ResetOnSave` in `NetLive.Show` listens for the server's `checkin_saved` event, resets the check-in form and returns focus to the call-sign field. It temporarily redirects focus for 300 ms because LiveView refocuses the submit button at a non-deterministic time after the acknowledgement. See [Net Logging and APRS](../workflows/net-logging-and-aprs.md).

## Safe-change notes

- Keep `id` unique per map, since `picker:set_point` and the form ids (`<id>-coordinates`, `-lat`, `-lng`, `-instructions`) derive from it.
- Keep `phx-update="ignore"` on hook-owned maps. Without it, LiveView patches would clobber Leaflet's DOM.
- Always give `label` text that names what the map shows. It is the accessible name, and pair `static_map` with a text listing.
- Validate any new coordinate input with `parse_coordinates/1` rather than trusting HTML constraints.
- Do not add npm packages for map code. Updating Leaflet means replacing files in `assets/vendor/leaflet` and `priv/static/images/leaflet/` and re-checking the vendored CSS image paths.
- Tests of map pages use `render_hook/3`, `form/3` and `assert_push_event/3` against the LiveView, since the JS itself is not unit-tested in the repository.
