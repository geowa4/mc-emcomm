---
type: Integration
title: Call-Sign License Lookup
description: How McEmcomm checks call signs against license records at callook.info and HamDB, including source fallback, caching, the privacy rules, and the profile, net and registration pages that use it.
tags: [integration, call-signs, callook, hamdb, licenses, privacy, caching, liveview]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-27T00:32:13.457Z
sources:
  - id: openwiki-source-c9827791916554caceac2b93
    resource: repo://lib/mc_emcomm_web/live/app_live/profile.ex
  - id: openwiki-source-1a58fc5a326fbcdb86ff6727
    resource: repo://lib/mc_emcomm_web/live/user_live/registration.ex
  - id: openwiki-source-dc6ffb9a29278302503f1e9e
    resource: repo://lib/mc_emcomm/callsigns.ex
  - id: openwiki-source-ee512d084bc9f5d6b0c625fe
    resource: repo://lib/mc_emcomm/callsigns/cache.ex
  - id: openwiki-source-c296ba4ab60abd0a31a037ca
    resource: repo://lib/mc_emcomm/callsigns/http.ex
  - id: openwiki-source-4ab19c6c5247a1aa27d0652e
    resource: repo://lib/mc_emcomm/callsigns/license.ex
  - id: openwiki-source-c193d40a6466211099cf8338
    resource: repo://SPEC.md
  - id: openwiki-source-ced7a814a54db7dcaad18afc
    resource: repo://test/mc_emcomm/callsigns_test.exs
generated: { by: "claude-code", at: "2026-12-27T00:32:13.457Z" }
---

# Call-Sign License Lookup

Call signs are typed by hand all over the app. `McEmcomm.Callsigns` (SPEC.md §34) checks them against public license records, so that a page can say whether a call sign exists and who holds it. **A match shows that a call sign is licensed, not that whoever typed it holds it.** Nothing is approved, linked or refused on the strength of one.

## Entry points

| Function | Returns | Used by |
|---|---|---|
| `lookup/1` | The whole record, address and coordinates included. Not cached. | The member's own profile |
| `identify/1` | The record without address or coordinates. Cached. | The net page and registration |

Both answer `{:ok, %License{}}`, `:not_found`, `:unavailable` (could not check) or `:invalid` (not shaped like a call sign, so nothing was sent).

`normalize/1` runs first: it trims, upcases, and drops an APRS SSID (`-7`) and portable prefixes or suffixes (`/P`, `VE3/`).

## Sources and fallback

```mermaid
flowchart TD
  In["normalized call sign"] --> US{"FCC shape?"}
  US -->|no| H["HamDB"]
  US -->|yes| C["callook.info"]
  C -->|record or invalid| A["answer"]
  C -->|cannot answer| S["HamDB stands in"]
  S -->|record| A
  S -->|not found or failed| U["unavailable"]
  H --> A
```

Caption: which service answers for a call sign, and when HamDB stands in for callook.info.

- callook.info's "invalid" is believed, and HamDB is not then asked, because it may still list a lapsed record.
- HamDB standing in may confirm a US call sign but not deny one: a new license may not have reached it, so its "not found" becomes `:unavailable`.
- `Callsigns.HTTP` gives each request two seconds in all and never retries. It sends only the call sign, plus the application name that HamDB's terms require in the URL. It drops the reason for a failure, because a decoding error would carry the response body.
- `Callook.parse/2` and `HamDB.parse/2` turn either answer into one `License` struct. Answers are untrusted: a missing or malformed field becomes `nil`, not an exception.
- `License.expired?/2` matters on its own: the FCC lists a license for a two-year grace period after it expires, when operating is not allowed.

## Cache

`Callsigns.Cache` is a supervised GenServer that owns a node-local `:ets` table and sweeps it hourly. `identify/1` keeps an answer for a day, or for an hour when it is `:not_found` or a US record that came from HamDB. `:unavailable` is never kept, so the next request tries again. The table starts empty after a restart.

## Where it appears

All three pages look up in the background with `start_async`, so a slow or dead service never delays saving.

- **Profile** (`AppLive.Profile`). The member presses "Look up license" (`#callsign-lookup-button`, 10 a minute per account). For a person, `#callsign-fill` copies name, license class and address into the form for review; nothing is saved until the member saves. `#callsign-use-point` saves the estimated coordinates as the QTH, and takes the point from the lookup held in the socket, never from the event. A club's record offers neither.
- **Net page** (`NetLive.Show`). While the net is live, `identify_guests/2` looks up each check-in that matches no member, on mount and whenever a check-in is added or changed, and shows the licensee, "Not in license records" or "License not checked" under the call sign. An ended net looks nothing up. Nothing is stored on the check-in, and the MCP tools do not return licensee names.
- **Registration** (`UserLive.Registration`). The page is public, so the hint says only whether the call sign is in license records or has expired, never a name. All visitors together get 30 lookups a minute, and a failure to check shows nothing.

The per-minute limits use the connector's `MCP.RateLimiter` with their own keys.

## Rules to keep

- A lookup must not delay or prevent saving, and "not found" must not reject a check-in or a registration.
- Use `identify/1`, not `lookup/1`, for anyone but the member looking at their own profile. A guest's address and coordinates must not be shown, stored or logged.
- Do not fill the cache in advance: HamDB's terms forbid bulk use.

See [Privacy and Retention](../operations/privacy-and-retention.md) for what leaves for third parties, [Net Logger](../concepts/net-logger.md) for the roster, [Membership and Accounts](../concepts/membership-and-accounts.md) for registration, and [System Overview](../architecture/system-overview.md) for the supervision tree.

## Tests

`config/test.exs` sets `:callsign_client` to `McEmcomm.CallsignMock`, so no test reaches either service, and `McEmcomm.CallsignFixtures` has answers about fictional licensees. `test/mc_emcomm/callsigns_test.exs` covers normalization, the fallback rules, malformed records and the cache. The page behaviour is in the profile, net page and registration LiveView tests.
