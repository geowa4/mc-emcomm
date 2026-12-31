---
type: testing
title: Test Strategy and Support
description: How the mc_emcomm test suite is organized and run, including the Ecto SQL sandbox, Mox storage mock, Swoosh test adapter, disabled config-gated processes, LiveView and PhoenixTest conventions, and the precommit and prepush quality gates.
tags: [testing, sandbox, mox, liveview-test, precommit, coverage]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-31T20:05:15.603Z
sources:
  - id: openwiki-source-164e2da859b5277df81c7d94
    resource: repo://.github/workflows/ci.yml
  - id: openwiki-source-fa15ffc6f9454a0d3c49d23a
    resource: repo://config/test.exs
  - id: openwiki-source-9d03ac9aea34d75e927ca1c9
    resource: repo://credo/async_global_state.ex
  - id: openwiki-source-b64d8f21cdd0d721a145c34a
    resource: repo://credo/markup_assertion.ex
  - id: openwiki-source-33d5629953d63ec6ef5e131d
    resource: repo://lib/mc_emcomm/storage.ex
  - id: openwiki-source-b6d5454407dd485db72748bc
    resource: repo://lib/mc_emcomm/storage/client.ex
  - id: openwiki-source-19fbc20699a8fb92055ed928
    resource: repo://mix.exs
  - id: openwiki-source-c193d40a6466211099cf8338
    resource: repo://SPEC.md
  - id: openwiki-source-3b3c66e629dfe5ebc8b89db5
    resource: repo://test/config/runtime_config_test.exs
  - id: openwiki-source-9085e1350fbb26fe4071bfd3
    resource: repo://test/deploy_scripts_test.exs
  - id: openwiki-source-92963c5f6983e09757957fff
    resource: repo://test/deploy_workflow_test.exs
  - id: openwiki-source-3395d62cf343e8e40f1b3b9b
    resource: repo://test/mc_emcomm_web/components/core_components_test.exs
  - id: openwiki-source-24b426754d68e35d7d2863da
    resource: repo://test/mc_emcomm_web/components/layouts_test.exs
  - id: openwiki-source-6dd25bcd89a48e01aa906460
    resource: repo://test/mc_emcomm_web/live_session_auth_test.exs
  - id: openwiki-source-fd5d37a12ba03703477dfab1
    resource: repo://test/mc_emcomm_web/live/admin_live/document_index_test.exs
  - id: openwiki-source-7e507d56f4ac2b946576fe75
    resource: repo://test/mc_emcomm_web/live/admin_live/member_index_test.exs
  - id: openwiki-source-2d669061c2cf3341e39e3752
    resource: repo://test/mc_emcomm_web/live/admin_live/operation_index_test.exs
  - id: openwiki-source-cf2c533c100e4a79f941c511
    resource: repo://test/mc_emcomm_web/live/admin_live/position_index_test.exs
  - id: openwiki-source-506c69849b3d615820f7379c
    resource: repo://test/mc_emcomm_web/live/app_live/profile_test.exs
  - id: openwiki-source-b6c80bbe44e5870b3755cb2d
    resource: repo://test/mc_emcomm_web/live/operation_live/public_show_test.exs
  - id: openwiki-source-2c50f4bff262bb220910afb3
    resource: repo://test/mc_emcomm_web/live/public_live/about_test.exs
  - id: openwiki-source-d87f782a2c3c0261e77cd6ac
    resource: repo://test/mc_emcomm_web/live/user_live/mail_failure_test.exs
  - id: openwiki-source-503a0140fe7203654cacb316
    resource: repo://test/mc_emcomm_web/plugs/cache_raw_body_test.exs
  - id: openwiki-source-d968407bafd60b03233b2feb
    resource: repo://test/mc_emcomm_web/plugs/content_security_policy_test.exs
  - id: openwiki-source-cf3f7b9a0dce0fb7f7fc5839
    resource: repo://test/mc_emcomm_web/plugs/mcp_rate_limit_test.exs
  - id: openwiki-source-31fbaa3e8a724cc3176174ad
    resource: repo://test/mc_emcomm/aprs/client_test.exs
  - id: openwiki-source-0cb922f97831c3013e955e2d
    resource: repo://test/mc_emcomm/gpx_test.exs
  - id: openwiki-source-699582266e9f83aafdca8cf2
    resource: repo://test/mc_emcomm/health/probe_failure_test.exs
  - id: openwiki-source-019303a841fe857f894818d8
    resource: repo://test/mc_emcomm/health/probe_test.exs
  - id: openwiki-source-4bfe8defae8b996894b5322f
    resource: repo://test/mc_emcomm/mcp/tools_test.exs
  - id: openwiki-source-66ed5ea8ad25787a54f8caee
    resource: repo://test/mc_emcomm/mcp/waypoint_tools_test.exs
  - id: openwiki-source-b6f2f11f5252116c64c35b85
    resource: repo://test/mc_emcomm/members_test.exs
  - id: openwiki-source-9f05fb0514367a4b7893f24a
    resource: repo://test/mc_emcomm/operations_test.exs
  - id: openwiki-source-649af6541797c2b829b8149e
    resource: repo://test/mix/tasks/sync_test.exs
  - id: openwiki-source-85642051dae70b0536e8ed98
    resource: repo://test/support/conn_case.ex
  - id: openwiki-source-acc999e7a139de3b1d32e34e
    resource: repo://test/support/data_case.ex
  - id: openwiki-source-7b432a03d4b37df1ae758591
    resource: repo://test/support/failing_body_adapter.ex
  - id: openwiki-source-52713c8da180f7a7bbff71a5
    resource: repo://test/support/failing_mail_adapter.ex
  - id: openwiki-source-2c92136a43926b20b1fa59ce
    resource: repo://test/support/fixtures/accounts_fixtures.ex
  - id: openwiki-source-665ac10069caf644e7c4be27
    resource: repo://test/support/fixtures/gpx/charity_ride.gpx
  - id: openwiki-source-8cd96065e963b9f4a3229081
    resource: repo://test/support/fixtures/gpx/rochester_road_cycling.gpx
  - id: openwiki-source-24370ec5b84f9bd9b7499cb3
    resource: repo://test/support/fixtures/mc_emcomm_fixtures.ex
  - id: openwiki-source-84cb3f6a0a8f77cbe1aae9e3
    resource: repo://test/support/mocks.ex
  - id: openwiki-source-33d14ebf5ff23e2d6595cb42
    resource: repo://test/support/race_case.ex
  - id: openwiki-source-cabfd575f099cb008fa280b1
    resource: repo://test/test_helper.exs
generated: { by: "claude-code", at: "2026-12-31T20:05:15.603Z" }
---


# Test Strategy and Support

The suite is plain ExUnit on Phoenix 1.8 and LiveView, run against a real PostGIS-enabled PostgreSQL. Every test case template, fixture module and mock lives in `test/support`, which is compiled only in `:test`. The few rules that are policy are in `SPEC.md` §18; the conventions are enforced by the checks in [Project Checks](project-checks.md). Contributor commands are in `CONTRIBUTING.md` § Testing. MCP-specific testing is covered in [MCP Testing](mcp-testing.md). How CI runs the suite is covered in [CI and Deploy Pipeline](../operations/ci-and-deploy-pipeline.md). The pre-merge routine is in [Change Checklist](../workflows/change-checklist.md).

## Stack and entrypoints

| Piece | Role |
| --- | --- |
| ExUnit, `Ecto.Adapters.SQL.Sandbox` | Test runner and per-test database isolation |
| `Phoenix.LiveViewTest`, `PhoenixTest`, `LazyHTML` | LiveView driving, endpoint-level flows, and parsed-HTML queries (`lazy_html` and `phoenix_test` are `:test`-only deps) |
| Mox | Stand-ins for the three behaviours that would leave the machine: storage, call-sign lookups, client metadata documents |
| Swoosh `Test` adapter | Captures mail instead of sending it |
| `stream_data` | Declared as a dev/test dependency; no test currently uses it |

`mix test` is aliased to run `ecto.create --quiet` and `ecto.migrate --quiet` first, so the test database (`mc_emcomm_test` plus the optional `MIX_TEST_PARTITION` suffix) is created and migrated automatically. `test/test_helper.exs` does two things: `ExUnit.start()` and putting the Repo sandbox in `:manual` mode, so no test touches the database unless a case template checked out a connection.

Useful commands (from `CONTRIBUTING.md`): `mix test path/to/test.exs:42` for one test, `mix test --failed`, `mix test --cover`, and `mix precommit` as the pre-commit gate. `precommit` and `prepush` run with `MIX_ENV=test` (`cli/0` in `mix.exs`).

## Test environment configuration

`config/test.exs` makes the application inert and deterministic:

- **Database.** Postgres on `localhost` with `postgres`/`postgres` credentials, port from `PGPORT`, pool `Ecto.Adapters.SQL.Sandbox`, pool size `System.schedulers_online() * 2`. Argon2 cost is dropped to `t_cost: 1, m_cost: 8` so password hashing is fast.
- **Endpoint.** `server: false`; `PhoenixTest` is pointed at `McEmcommWeb.Endpoint` and drives it directly.
- **Mailer.** `Swoosh.Adapters.Test`, with the Swoosh API client disabled.
- **Storage.** `:storage_client` is `McEmcomm.StorageMock` and `s3_bucket` is `"mc-emcomm-test"`, so no code reaches a real bucket.
- **Other outside services.** `:callsign_client` is `McEmcomm.CallsignMock` and `:client_metadata_fetcher` is `McEmcomm.ClientMetadataMock`, so no test reaches callook.info, HamDB or a client's URL.
- **Background processes switched off.** `:start_retention_scrubber`, `:start_health_probe` and `:start_aprs_client` are all `false`. The comments in the config give the reasons. The health probe's boot-time query races the sandbox mode flip. The APRS-IS client would open a real socket and query outside the sandbox. The sighting scrub is exercised directly through `McEmcomm.Sightings.scrub_before/1`. Tests for the scrubber, the probe and the APRS client start their own supervised instance; the scrubber's `:tasks` option lets a test pass tasks that fail.
- **Metrics port** is `0`, so the OS picks a free port.
- **MCP** (always on, as in every environment) gets a very large `rate_limit` (100,000) so the suite never trips the limiter. `McEmcommWeb.Plugs.MCPRateLimitTest` lowers it itself.
- **Resend webhook secret** is fixed, so `McEmcomm.ResendHelpers.sign_webhook/3` can produce valid Svix-style signatures.
- LiveView's expensive runtime checks are on, the plug init mode is `:runtime`, and the logger level is `:warning`.

## Case templates and the sandbox

`McEmcomm.DataCase` and `McEmcommWeb.ConnCase` both call `McEmcomm.DataCase.setup_sandbox/1`. It starts a sandbox owner with `shared: not tags[:async]` and stops it in `on_exit`. This yields the central concurrency rule:

- `async: true` tests get a private connection. Only the test process, and processes it spawns with `$callers` or allowances, can reach the repo.
- `async: false` tests run the sandbox in shared mode, so any process, such as a started GenServer, can query on the test's connection without an explicit allowance.

`DataCase` imports `Ecto`, `Ecto.Changeset` and `Ecto.Query`, aliases `Repo`, and provides `errors_on/1`, which turns changeset errors into a map of messages for assertions.

`ConnCase` sets `@endpoint`, imports `Plug.Conn`, `Phoenix.ConnTest`, `PhoenixTest`, verified routes (`~p`), and supplies `conn: build_conn()` in the context. Its helpers:

- `register_and_log_in_user/1` (a `setup` callback): creates a user, builds a `Scope`, and logs in. It honours a `:token_authenticated_at` tag, which tests use for sudo-mode freshness.
- `log_in_user/3`: generates a real session token and puts it in the test session.
- `put_pending_two_factor/3`: parks a half-finished 2FA login in the session via `UserAuth.build_pending_two_factor/4`, with `:at` and `:attempts` overrides to simulate expiry and lockout, and `:primary_factor` (`:password` unless given).
- `assert_logged_in_menu/2`: fetches `/` and proves the signed-in navigation shows, so a login is verified by a subsequent request and not just a redirect.

## Fixtures

Fixtures call the real context functions, never raw inserts, so they exercise production validations and state transitions.

- `McEmcomm.AccountsFixtures` (`test/support/fixtures/accounts_fixtures.ex`): `user_fixture/1` registers a user and confirms them through a real magic-link flow. `extract_user_token/1` reads the token out of the captured email body. It also has TOTP helpers (`enable_totp_fixture/1` rewinds `totp_last_used_at` so a code from the current window can be used immediately), `user_with_totp_fixture/1`, and `override_token_authenticated_at/2`.
- `McEmcomm.McEmcommFixtures` (`test/support/fixtures/mc_emcomm_fixtures.ex`): domain fixtures for members, operations, assets, documents, positions, capabilities, courses, certifications, default locations, nets and APRS positions. `member_fixture/1` reaches `:approved` by creating an admin user and calling `Members.transition_status/3`, rather than writing the status directly. `pending_member_fixture/1` stops before approval. `admin_scope_fixture/0` and `member_scope_fixture/1` return `Scope` structs. `operation_fixture/2` creates an operation that is active now, with one 500 m geofence at Rochester, NY (`geo_point/2` builds `%Geo.Point{srid: 4326}`; note `{lng, lat}` order).
- `operation_attachment_fixture/2` records an attachment row on an operation (default `course.gpx`, `application/gpx+xml`, a unique `operation-attachments/<n>.gpx` key) **without storing any object**, because storage is mocked. Tests that need the file's contents stub `get_object` themselves (see [GPX fixtures](#gpx-fixtures)).
- `net_session_fixture/2` gives each net a unique `aprs_keyword` (`unique_aprs_keyword/0`). The comment explains why: the partial unique index on active nets would otherwise make one async sandbox block on another's uncommitted row.
- Names and keys use `System.unique_integer/0`, so concurrent tests don't collide. `document_fixture/1` follows this for its title and storage key.
- Position names and sort orders are unique in the database, and a sandbox holds a value until its test ends, so async tests sharing one can deadlock. `position_fixture/1` starts its default `sort_order` at 1,000 and above. A module that sets either value, or reorders positions (which writes 1..n), declares `group: :positions` on its case template (`members_test.exs`, `member_index_test.exs`, `position_index_test.exs` and `about_test.exs` do).
- `McEmcomm.OAuthFixtures`, `McEmcommWeb.MCPHelpers` and `McEmcomm.ResendHelpers` cover the OAuth, MCP request-building and webhook-signing needs. See [MCP Testing](mcp-testing.md) for the first two.

## Mox for what leaves the machine

`test/support/mocks.ex` defines three mocks. `McEmcomm.CallsignMock` (`Callsigns.Client`) and `McEmcomm.ClientMetadataMock` (`OAuth.ClientMetadata.Fetcher`) each have one callback, `fetch`; `McEmcomm.CallsignFixtures` has answers shaped like the two license services', about fictional licensees. The rest of this section is about storage.

`test/support/mocks.ex` defines `McEmcomm.StorageMock` with `Mox.defmock(..., for: McEmcomm.Storage.Client)`. The behaviour has five callbacks: `presign_upload/2`, `presign_download_url/1`, `get_object/1` (returns `{:ok, binary}` or `{:error, term}`), `delete_object/1` and `copy_object/2`. `McEmcomm.Storage` is a thin facade that resolves its client on every call with `Application.get_env(:mc_emcomm, :storage_client, McEmcomm.Storage.S3)`, so the test config swaps in the mock and call sites need no changes. The mock is defined in `test/support`, not `test_helper.exs`, so it exists at compile time for `compile --warnings-as-errors`.

Tests that touch storage use `import Mox`, `setup :verify_on_exit!`, and `expect/3` or `stub/3`. They sit in the document, operation-attachment, account-merge, resources, operations (GPX import and copy), operation LiveView and MCP tools tests. A missing expected call fails the test, and an unexpected call raises.

`test/mc_emcomm_web/live/admin_live/document_index_test.exs` is the reference for a storage-touching admin LiveView test. It is `async: true`, logs in an admin from `McEmcommFixtures.admin_scope_fixture/0`, and expects only `StorageMock.presign_upload/2`, returning a presign map with a `url` and `fields`. It then drives the upload with `file_input/4` and `render_upload/2` on `#document-form`, with no object ever stored. Its three tests cover:

- The full upload, deactivate and delete lifecycle against `McEmcomm.Content`.
- The "Members only" checkbox, which starts checked, stays unchecked once the admin has unchecked it and picked a file, and returns to checked for the next document.
- The title field, which keeps its value until a document has actually been uploaded and is only then emptied.

The last two assert on input selectors such as `input[name='members_only'][checked]` and `input[name='title'][value='Flyer']` with `has_element?/2`, in line with the [assertion style](#assertion-style-element-ids-and-semantic-selectors) below. See [Catalogs and Content](../concepts/catalogs-and-content.md) for the behaviour under test.

The `get_object` callback is what lets GPX import be tested without a bucket. Only `Operations.import_gpx/1` and `Operations.read_waypoints/1` read objects, through one private function, so tests express each outcome through the stubbed return: GPX XML for success, `{:error, {:http_status, 404}}` for an unreadable object (`{:error, :unavailable}`), and non-GPX content such as `"<html>not gpx</html>"` for `{:error, :invalid_gpx}`. `McEmcomm.Storage.S3` (the real ReqS3 client) is never exercised and is excluded from coverage. Mox is not used anywhere else. Other external boundaries are replaced differently, as described next.

## GPX fixtures

Real GPX documents live in `test/support/fixtures/gpx/` and are read from disk with `McEmcommFixtures.gpx_fixture/1`, which resolves the name relative to the fixtures directory (`File.read!`, so a wrong name fails loudly). `test/mc_emcomm/gpx_test.exs` reads the same directory directly for pure parser tests. See [GPX routes](../concepts/gpx-routes.md) for the behaviour being tested.

| File | Shape | What tests use it for |
| --- | --- | --- |
| `charity_ride.gpx` | A GPX 1.1 file with a Garmin extension namespace: one `rte` ("25 Mile Loop"), a two-segment `trk` ("50 Mile Loop") and an unnamed track, plus four waypoints | The adversarial file. It contains a blank-named waypoint, an out-of-range latitude (`91.0`), a non-numeric `lat`, an empty `trkseg`, `ele`/`time` data and extensions that must be ignored. Tests assert three routes in order (the unnamed one named `course 3` after the attachment file), a segment gap that is not counted in `length_m`, and waypoints `Start / Finish`, `Rest Stop 1`, `Waypoint 3`. |
| `rochester_road_cycling.gpx` | One long recorded `trk` with a single segment of about 190 points and no waypoints | Simplification (fewer stored points, identical first and last point, `length_m > 30_000`), replace-on-reimport, route copying, cascade delete, and the "no routes" assertions. |

Where they are consumed: `operations_test.exs` (`import_gpx/1`, `read_waypoints/1`, `copy_operation/3`), `mcp/tools_test.exs` (`list_op_routes` and attachment downloads), `mcp/waypoint_tools_test.exs` (`list_op_waypoints`, `import_op_waypoints`), `admin_live/operation_index_test.exs` (upload, "Read GPX again", waypoint picker), and `operation_live/show_test.exs` and `public_show_test.exs` (members-only display). All follow one pattern: create an operation and an attachment fixture, `expect(StorageMock, :get_object, ...)` returning `{:ok, McEmcommFixtures.gpx_fixture(name)}` or inline GPX, then call `Operations.import_gpx/1` or the page or tool under test. Small malformed or hostile inputs (DTD entities, prefixed elements, a byte-order mark, truncated XML) are written inline in `gpx_test.exs` rather than added as files.

To add a new GPX case, prefer an inline string for a one-off edge, and add a file only for realistic, larger data. Keep the `creator="mc-emcomm test fixture"` marker so it is clear the data is synthetic.

## Failing adapters and fake servers

Error branches are covered with purpose-built stand-ins, not mocks:

- `McEmcomm.FailingMailAdapter` is a Swoosh adapter whose `deliver/2` returns `{:error, {400, %{"message" => "API key is invalid", ...}}}`, the shape the Resend adapter produces. Tests swap it into `McEmcomm.Mailer` config with `Application.put_env` and restore it in `on_exit`. `UserLive.MailFailureTest` does this and asserts that registration keeps the account, that magic-link login keeps its neutral flash, that an email change reports failure, and that a two-factor lock holds, a recovery code still logs in, and the log names the user by id only. It also uses `capture_log` to check the logged cause. The user fixtures send mail, so they must be created *before* the swap.
- `McEmcommWeb.FailingBodyAdapter` implements only `read_req_body/2` and returns `{:error, :timeout}`. Swap it into a `Plug.Test` conn's `adapter` to hit the body-read error branch of readers such as the raw-body cache.
- `McEmcomm.Aprs.ClientTest` opens a real `:gen_tcp` listener on an ephemeral port, starts the client under `start_supervised!` pointed at it, and plays the APRS-IS server by hand (login line, `# logresp`, garbage, packets). It asserts the exact filter strings the client sends and the `{:checkin_added, ...}` PubSub message.
- `Health.ProbeFailureTest` deliberately runs in async (private sandbox) mode and uses `spawn/1`, not `Task`, so the sandbox allowance is not inherited. It proves `Probe.check/0` returns `false` rather than crashing when the repo is unreachable.

## Async versus synchronous tests

A test may be `async: true` only if it shares no mutable global state. The Credo check `McEmcomm.Credo.AsyncGlobalState` (`MC0006`) refuses an `async: true` module that changes the application or OS environment, the working directory or global Mox. The global state in use, and the tests that touch it:

| Global state | Synchronous tests |
| --- | --- |
| APRS-IS client process and its socket | `test/mc_emcomm/aprs/client_test.exs` |
| Readiness flag (`:persistent_term` key `{Probe, :ready?}`) and the shared probe process | `test/mc_emcomm/health/probe_test.exs`, `controllers/health_controller_test.exs` |
| Mailer adapter swap (global app env) | `live/user_live/mail_failure_test.exs`, `login_local_mail_test.exs` |
| Storage URL env (`:storage_url`) | `plugs/content_security_policy_test.exs` |
| Working directory, Mix shell, git env | `test/mix/tasks/sync_test.exs` |
| MCP rate-limit override (`:mcp` env) | `plugs/mcp_rate_limit_test.exs` |
| OS environment variables | `test/config/runtime_config_test.exs` |
| Committed rows on real connections (`McEmcomm.RaceCase`) | `test/mc_emcomm/state_race_test.exs` |

Rules of thumb that follow from the code:

- Any test that does `Application.put_env` must be `async: false` and restore the original value in `on_exit`. The CSP test restores via `fetch_env`, deleting the key if it was previously unset.
- Any test that starts a process needing the database must either be `async: false` (shared sandbox) or explicitly allow it.
- `Mix.Tasks.Sync` tests use `@moduletag :tmp_dir`, build bare-origin plus clone git repos, isolate git config via `GIT_CONFIG_GLOBAL` and `GIT_CONFIG_NOSYSTEM`, unset `GIT_DIR`, `GIT_WORK_TREE`, `GIT_INDEX_FILE`, `GIT_COMMON_DIR` and `GIT_PREFIX` (a git hook such as `pre-push` exports them, and inherited they would point every fixture command at the developer's own repository), restore all of these in `on_exit`, and swap in `Mix.Shell.Process`. They `cd` into the repo, which is why they cannot run concurrently.
- Everything else, including most LiveView, context and plug tests, is `async: true`. Uniqueness helpers (`System.unique_integer`, `unique_aprs_keyword/0`) exist so that it can be.

## Races between requests

The sandbox gives a test one connection, on which nothing ever blocks, so it cannot show that two requests interleave safely. `McEmcomm.RaceCase` (`test/support/race_case.ex`) can: `race/3` runs one operation, starts a second in another process right after a chosen query of the first, and lets the first continue once the second has finished or is waiting on a lock. `state_race_test.exs` uses it for nets, positions, email addresses, TOTP codes and OAuth refresh. These tests commit and then empty the tables, so they are never `async`, and two test runs must not share a database.

The sequential half, stale structs and pages left open, is in `test/mc_emcomm/state_invariants_test.exs` and `test/mc_emcomm_web/state_invariants_test.exs`, which use the normal case templates.

## Assertion style: element IDs and semantic selectors

The project rule, enforced by `McEmcomm.Credo.MarkupAssertion` (`MC0005`), is that tests assert against element IDs and semantic selectors that templates deliberately expose, not against raw HTML strings. In practice:

- LiveView tests drive the UI with `live/2`, then `form(lv, "#registration_form", ...)`, `element(lv, "#document-form")` and `has_element?(lv, "#nav-home")`. Authors add stable DOM IDs in templates for exactly this purpose.
- Component tests render with `rendered_to_string/1`, parse with `LazyHTML.from_fragment/1`, and query with `LazyHTML.query/2` and `LazyHTML.attribute/2` (see `core_components_test.exs`). They never regex the markup.
- Substring checks on rendered text, like `assert html =~ "About"` in `live_session_auth_test.exs`, appear for user-visible copy. They are not the way to verify structure or wiring.

### Authorization tests

`test/mc_emcomm_web/live_session_auth_test.exs` is the model for gate tests: one test per `live_session` rule (SPEC §18 requires a test for every tier gate). `route_policy_test.exs` checks the router as a whole, so a new route cannot miss its gate.

- `:public` (`/about`) is reachable anonymously.
- `:member` (`/app`, via `MemberAuth :require_member`): an anonymous visitor is redirected to `/users/log-in`. A logged-in user with no member profile, or a *pending* member, is redirected to `/`. An approved member and an admin without a member profile are allowed in.
- `:profile` (`/app/profile`, via `MemberAuth :require_profile`): pending and approved members and admins are allowed in; rejected, inactive and profile-less users are redirected.
- `:admin` (`/admin`, via `:require_admin`): anonymous goes to `/users/log-in`, a non-admin member goes to `/`, and an admin gets in.

These assert on `{:error, {:redirect, %{to: ...}}}` from `live/2`, so they test the mount-time gate and not just the rendered page.

### Accessibility assertions

Accessibility requirements (SPEC §23) are tests, and SPEC §18 says they MUST be kept. They use the same selector approach:

- `layouts_test.exs`: skip link `a#skip-to-content[href='#main-content']` landing on `main#main-content[tabindex='-1']`, a `nav[aria-label='Main']` landmark, native `details`/`summary` menus with `aria-label`, and a `#theme-toggle[role='group']` whose buttons have labels.
- `core_components_test.exs`: input errors are wired through `aria-invalid` and `aria-describedby` pointing at `email-error-0 email-error-1`, modals carry `aria-labelledby`, and decorative icons are `aria-hidden`.
- Maps are `role='application'` (or `region` for the directory) with an `aria-label`, in the profile, default-location and directory tests.
- The profile page checks labelled sections and `aria-describedby` on capability switches. The position admin checks named move buttons such as `aria-label='Move President down'`. The login test checks the password-toggle `aria-controls` and `aria-pressed`.

When you add UI, add an ID and an ARIA assertion in the same change.

## Real PostGIS requirement

Geography columns (member QTH points, operation locations, sighting points, net check-in locations) and the `ST_DWithin`-style geofence matching only work on PostGIS, so the suite never fakes the database. Fixtures build real `%Geo.Point{srid: 4326}` values and insert them. CI runs against a `postgis/postgis:18-3.7` service container, and local dev uses the Alpine variant of the same image (`18-3.7-alpine`). Running `mix test` without a PostGIS-enabled Postgres on the configured host and port will fail at migration time. See [CI and Deploy Pipeline](../operations/ci-and-deploy-pipeline.md) for the CI service definition.

## Coverage gate

`mix test --cover` enforces a 90% summary threshold, set in `test_coverage/0` of `mix.exs`. CI runs it, as does `mix prepush`; `mix precommit` runs plain `mix test`. The percentage is meant to reflect product code, so `ignore_modules` excludes:

- Developer tooling that needs a real podman (`Mix.Podman`, `Mix.Tasks.Podman.*`, `Mix.Tasks.Dev.Server`).
- The release-time migrator `McEmcomm.Release`, which runs outside the sandbox.
- Test scaffolding compiled from `test/support`: the case templates, fixtures, `ResendHelpers`, `FailingBodyAdapter`, `MCPHelpers`, `StorageMock` and `CallsignMock`.
- The real S3 client `McEmcomm.Storage.S3`, the real call-sign client `McEmcomm.Callsigns.HTTP`, and the generated `McEmcomm.PostgrexTypes`.

Note that `FailingMailAdapter` is not in this list. If you add a new support module, check whether it needs excluding. `mix prepush` is the full local mirror of CI (audits, formatting, `compile --warnings-as-errors`, `credo --strict`, sobelow, the bridge check, `test --cover`, dialyzer in dev).

## Where tests live

`test/` mirrors `lib/`: `test/mc_emcomm/` for contexts and OTP processes, `test/mc_emcomm_web/` for the web layer, and `test/mix/` for tasks.

| Domain | Tests |
| --- | --- |
| Accounts, scope, notifier, 2FA, account merge | `test/mc_emcomm/accounts*`, `account_merge_test.exs`, `test/mc_emcomm_web/user_auth_test.exs`, `live/user_live/*`, `controllers/user_session_controller_test.exs` |
| Members, positions, directory, deletion | `test/mc_emcomm/members*`, `live/app_live/*`, `live/admin_live/member_index_test.exs`, `position_index_test.exs` |
| Operations and RSVPs | `operations_test.exs`, `live/operation_live/*`, `live/admin_live/operation_index_test.exs` |
| Sightings and inventory | `sightings_test.exs`, `retention_scrubber_test.exs`, `live/sighting_live/*`, `live/inventory_live/*`, `plugs/record_sighting_test.exs` |
| Net logger and APRS | `net_test.exs`, `net_aprs_test.exs`, `aprs/*`, `live/net_live/*`, `active_net_test.exs` |
| Locations, content, catalogs (capabilities, courses, certifications) | `locations_test.exs`, `live/admin_live/*_index_test.exs`, `live/public_live/*` |
| GPX routes | `gpx_test.exs` (pure parser), `operations_test.exs` (`import_gpx/1`, copy), `live/admin_live/operation_index_test.exs`, `live/operation_live/show_test.exs`, `public_show_test.exs`; fixtures in `test/support/fixtures/gpx` |
| MCP and OAuth | `test/mc_emcomm/mcp/*` (`tools_test.exs` and the per-feature files drive tools through `Registry.call/3`), `oauth/*`, `test/mc_emcomm_web/mcp/*`, `controllers/oauth_controller_test.exs`, `live/oauth_live/consent_test.exs`, `plugs/mcp_rate_limit_test.exs` (see [MCP Testing](mcp-testing.md)) |
| Inbound webhooks | `inbound_test.exs`, `controllers/webhook_controller_test.exs`, `plugs/cache_raw_body_test.exs` |
| Health, metrics, telemetry, release | `health/*`, `controllers/health_controller_test.exs`, `metrics_endpoint_test.exs`, `telemetry_test.exs`, `prom_ex_mcp_plugin_test.exs`, `release_test.exs` |
| Security headers, SEO, caching | `plugs/content_security_policy_test.exs`, `cache_control_test.exs`, `seo_controller_test.exs`, `seo_metadata_test.exs`, `plugs/trace_context_test.exs` |
| Components and layouts (accessibility) | `components/core_components_test.exs`, `components/layouts_test.exs` |
| Dev tooling and repo lint | `test/mix/tasks/sync_test.exs`, `test/deploy_workflow_test.exs`, `test/deploy_scripts_test.exs`, `test/project/*`, `test/credo/project_checks_test.exs` |
| Contracts (schema, routes, MCP tools, templates) | `test/mc_emcomm/schema_contract_test.exs`, `test/mc_emcomm_web/route_policy_test.exs`, `test/mc_emcomm/mcp/tool_catalog_test.exs`, `test/mc_emcomm_web/template_contract_test.exs` |
| Stale state and races | `state_invariants_test.exs` (core and web), `state_race_test.exs` |
| Production runtime config | `test/config/runtime_config_test.exs` |

`deploy_workflow_test.exs` is a repository lint rather than a behaviour test. Stage deploys are manual, so it fails if a `deploy*.yml` workflow triggers on `push`, `workflow_run` or `schedule`; that is its only check. `deploy_scripts_test.exs` lints `deploy/do/`: exactly four executable scripts that pass `bash -n` (and `shellcheck` when it is installed), the droplet and database sizing and extensions in `provision.sh`, systemd units that read the root-only env files and no longer depend on a local `postgresql.service`, and the handling of the Erlang cookie. It also runs `provision.sh` with stub `doctl`, `aws` and `ssh` commands first on `PATH`, using ExUnit's `:tmp_dir`, to check what a rerun and a failure do; copy that pattern to test another script without touching a real service. See [CI and Deployment Guards](../operations/ci-and-deploy-pipeline.md).

`runtime_config_test.exs` evaluates `config/runtime.exs` as `:prod` with `Config.Reader.read!/2` and a controlled set of environment variables, checking the database TLS branches (plain TCP by default, `verify_peer` against `DATABASE_CA_CERT_FILE` with SNI set to the `DATABASE_URL` host, or the OS trust store with `DATABASE_SSL=true`) and that `BUCKET_NAME` becomes `s3_bucket`. It is `async: false` because it mutates the OS environment, and it restores every variable it touched afterwards.

## Adding a test: checklist

1. Choose `DataCase` for contexts and `ConnCase` for anything touching the endpoint or LiveView. Use bare `ExUnit.Case, async: true` for pure functions and component rendering.
2. Default to `async: true`. Switch to `async: false` only for global state (app env, `:persistent_term`, a named process, the working directory), and restore it in `on_exit`.
3. Build data with the fixtures. Reach `approved` through a transition and give APRS keywords unique values.
4. For storage, `import Mox`, `setup :verify_on_exit!`, and expect `McEmcomm.StorageMock` calls. Never call real S3.
5. Add an element ID in the template and assert with `has_element?/2` or `element/2`. Keep or add the matching ARIA assertion.
6. When the code decides from a row's state and then writes, add a `RaceCase` test, or at least one with a stale struct.
7. Exercise error paths with a failing adapter or fake server rather than skipping them, since the 90% gate counts them.
8. Run the single test, then `mix precommit`. For changes that touch CI-only steps, run `mix prepush`.
