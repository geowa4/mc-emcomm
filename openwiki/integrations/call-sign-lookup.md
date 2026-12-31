---
type: Integration
title: Call-Sign License Lookup
description: How McEmcomm checks call signs against license records at callook.info and HamDB, including source fallback, caching, the privacy rules, and the profile, net and registration pages that use it.
tags: [integration, call-signs, callook, hamdb, licenses, privacy, caching, liveview]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-31T20:05:15.603Z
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
  - id: openwiki-source-942365b4d224ec4424781099
    resource: repo://lib/mc_emcomm/mcp/tools/license_sync.ex
  - id: openwiki-source-5a0286e0f6077ec2d655fde6
    resource: repo://lib/mc_emcomm/members/license_sync.ex
  - id: openwiki-source-c193d40a6466211099cf8338
    resource: repo://SPEC.md
  - id: openwiki-source-ced7a814a54db7dcaad18afc
    resource: repo://test/mc_emcomm/callsigns_test.exs
generated: { by: "claude-code", at: "2026-12-31T20:05:15.603Z" }
---

# Call-Sign License Lookup

Call signs are typed by hand all over the app. `McEmcomm.Callsigns` (SPEC.md §34) checks them against public license records, so that a page can say whether a call sign exists and who holds it. **A match shows that a call sign is licensed, not that whoever typed it holds it.** Nothing is approved, linked or refused on the strength of one.

## Entry points

| Function | Returns | Used by |
|---|---|---|
| `lookup/1` | The whole record, address and coordinates included. Not cached. | License sync (`Members.LicenseSync`) |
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

The pages look up in the background with `start_async`, so a slow or dead service never delays saving.

- **License sync** (below), from the member's profile, the admin member list and the MCP sync tools.
- **Net page** (`NetLive.Show`). While the net is live, `identify_guests/2` looks up each check-in that matches no member, on mount and whenever a check-in is added or changed, and shows the licensee, "Not in license records" or "License not checked" under the call sign. An ended net looks nothing up. Nothing is stored on the check-in, and the MCP tools do not return licensee names.
- **Registration** (`UserLive.Registration`). The page is public, so the hint says only whether the call sign is in license records or has expired, never a name. All visitors together get 30 lookups a minute, and a failure to check shows nothing.

The per-minute limits use the connector's `MCP.RateLimiter` with their own keys.

## License sync

`McEmcomm.Members.LicenseSync` brings a profile in line with the license record of the **saved** call sign, in two steps with nothing stored in between.

1. `propose(member_id, user)` looks the call sign up and lists what would change among `name`, `license_class`, `qth_address` and `qth_point`. Comparison ignores case, spacing, and coordinate differences past four decimals. A club's license proposes nothing.
2. `accept(proposal, fields)` locks the member row and saves only the chosen fields. If the profile has changed so that the proposal would read differently, it returns `:stale` and saves nothing.

Only approved members can be synced: a match does not show that whoever typed a call sign holds it, so a pending member must not be handed the licensee's address. Lookups are limited to 10 a minute per acting account.

- **Web.** "Sync from license" (`#license-sync-button`) on the profile, and a per-member button on the admin member list, both open the same review component (`LicenseSyncComponents`). The profile refuses while a new call sign is typed but unsaved, and accepting keeps other unsaved typing.
- **MCP.** `propose_my_sync` / `accept_my_sync` for the signed-in member and `propose_member_sync` / `accept_member_sync` for administrators. The connector remembers nothing between requests, so accept looks the license up again and saves only if the proposal's `proposal_id` (a digest of member, call sign and changes) matches the one shown. A caller picks fields and never supplies values.

## Rules to keep

- A lookup must not delay or prevent saving, and "not found" must not reject a check-in or a registration.
- Use `identify/1`, not `lookup/1`, anywhere but license sync, which only approved members and administrators reach. A guest's address and coordinates must not be shown, stored or logged.
- Do not fill the cache in advance: HamDB's terms forbid bulk use.

See [Privacy and Retention](../operations/privacy-and-retention.md) for what leaves for third parties, [Net Logger](../concepts/net-logger.md) for the roster, [Membership and Accounts](../concepts/membership-and-accounts.md) for registration, and [System Overview](../architecture/system-overview.md) for the supervision tree.

## Tests

`config/test.exs` sets `:callsign_client` to `McEmcomm.CallsignMock`, so no test reaches either service, and `McEmcomm.CallsignFixtures` has answers about fictional licensees. `test/mc_emcomm/callsigns_test.exs` covers normalization, the fallback rules, malformed records and the cache. License sync is covered by `test/mc_emcomm/members/license_sync_test.exs` and `test/mc_emcomm/mcp/license_sync_tools_test.exs`. The page behaviour is in the profile, admin member list, net page and registration LiveView tests.
