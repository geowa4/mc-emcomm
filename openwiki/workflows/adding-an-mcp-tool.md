---
type: workflow
title: Adding or Changing an MCP Tool
description: Step-by-step recipe for implementing a new MCP tool (or changing one) as a thin adapter over existing contexts, including schemas, scope and role, registry ordering, annotation hints, output validation, pagination, and the tests and spec updates that must accompany it.
tags: [mcp, tools, registry, json-schema, oauth-scopes, pagination, workflow, elixir]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-31T20:05:15.603Z
sources:
  - id: openwiki-source-5a0b89229d356d4ad9d06e0e
    resource: repo://lib/mc_emcomm/mcp/cursor.ex
  - id: openwiki-source-01012681a0a86179fa6e78e0
    resource: repo://lib/mc_emcomm/mcp/schema.ex
  - id: openwiki-source-36fa8d2d22d24590721b4754
    resource: repo://lib/mc_emcomm/mcp/schemas.ex
  - id: openwiki-source-ed0dcab007a2a1161210d5b8
    resource: repo://lib/mc_emcomm/mcp/tool.ex
  - id: openwiki-source-9e05d0d8cb5f0f24a0170003
    resource: repo://lib/mc_emcomm/mcp/tools/checkin_location.ex
  - id: openwiki-source-47480a34eee86ced6350c985
    resource: repo://lib/mc_emcomm/mcp/tools/create_op.ex
  - id: openwiki-source-5c79bb78c731b886fb305adb
    resource: repo://lib/mc_emcomm/mcp/tools/delete_op.ex
  - id: openwiki-source-2d4871b3fc9ae78c52999792
    resource: repo://lib/mc_emcomm/mcp/tools/nearest_stations.ex
  - id: openwiki-source-ea740fc230b09dc20bbe9500
    resource: repo://lib/mc_emcomm/mcp/tools/positions.ex
  - id: openwiki-source-26b458bc869f82c919ba30be
    resource: repo://lib/mc_emcomm/mcp/tools/present.ex
  - id: openwiki-source-f0afe76aa9dbdb89f1e3f95f
    resource: repo://lib/mc_emcomm/mcp/tools/registry.ex
  - id: openwiki-source-98602504c5faab17a07e96e3
    resource: repo://lib/mc_emcomm/mcp/tools/rsvp_op.ex
  - id: openwiki-source-f893e9bcfa12803b351c4f87
    resource: repo://lib/mc_emcomm/mcp/tools/search_members.ex
  - id: openwiki-source-fa3677594b4fbee792f17d0b
    resource: repo://lib/mc_emcomm/mcp/tools/support.ex
  - id: openwiki-source-1ff87e6b492f6303ff8d003f
    resource: repo://lib/mc_emcomm/mcp/tools/update_op.ex
  - id: openwiki-source-dc4ae283b51cb859acc6d116
    resource: repo://lib/mc_emcomm/mcp/tools/waypoints.ex
  - id: openwiki-source-f51569143a29794cae9000c6
    resource: repo://lib/mc_emcomm/oauth/scopes.ex
  - id: openwiki-source-c193d40a6466211099cf8338
    resource: repo://SPEC.md
  - id: openwiki-source-697ec8c389c908e7ef21308c
    resource: repo://test/mc_emcomm_web/mcp/transport_test.exs
  - id: openwiki-source-7ec511b76b3b710ccb295e49
    resource: repo://test/mc_emcomm/mcp/position_tools_test.exs
  - id: openwiki-source-8e79a2d91b82b589cc7e7fe1
    resource: repo://test/mc_emcomm/mcp/tool_catalog_test.exs
  - id: openwiki-source-4bfe8defae8b996894b5322f
    resource: repo://test/mc_emcomm/mcp/tools_test.exs
  - id: openwiki-source-05cd7e257c2a2b8ee8c72cd8
    resource: repo://test/support/mcp_helpers.ex
generated: { by: "claude-code", at: "2026-12-31T20:05:15.603Z" }
---

# Adding or Changing an MCP Tool

An MCP tool in this app is a **thin adapter** over an existing context function. It declares its wire description, the OAuth scope a token must carry, and the role the caller's *live* account must hold, and then translates between the MCP argument map and the context. Everything else (business rules, authorization, persistence) already lives in the contexts that the LiveViews use. If a tool needs new behavior, add it to the context first and have both the web UI and the tool call it.

For the surrounding system see [MCP Connector](../integrations/mcp-connector.md), the tier model in [Permissions and Tiers](../concepts/permissions-and-tiers.md), and the test layers in [MCP Testing](../testing/mcp-testing.md).

## Ground rules

- **Reads and writes are separate tools.** Never make one tool that lists *or* mutates depending on arguments. (`list_ops` reads; `create_op`, `update_op`, `delete_op` write.)
- **No duplicated business logic or authorization in tools.** The tool calls the context function as the authenticated user. Role and scope gates are *declared* (`required_role/0`, `required_scope/0`) and enforced by the registry, not re-implemented in `run/2`. The only in-tool checks are ones that mirror a web-UI refusal the context cannot express, such as needing the caller's own approved member profile.
- **Names are `snake_case` and at most 30 characters**, domain-prefixed where it disambiguates (`list_op_rsvps`, `mark_op_attendance`). Names must be unique across the registry.
- Every tool has a non-empty `title` and `description`, an `inputSchema`, an `outputSchema`, and accurate hint annotations.
- Never return more data than the same tier sees on the website. Serialize through `McEmcomm.MCP.Tools.Present`, which deliberately omits addresses, coordinates, and emergency contacts for member-tier views.

## The Tool behaviour

`McEmcomm.MCP.Tool` defines the callbacks every tool implements: `name/0`, `title/0`, `description/0`, `input_schema/0`, `output_schema/0`, `annotations/0`, `required_scope/0`, `required_role/0` (`:pending`, `:member` or `:admin`), and `run/2`. `use McEmcomm.MCP.Tool` declares the behaviour and also imports `McEmcomm.MCP.Tools.Support` and aliases `Context` and `Schemas`, so tool modules reference `Schemas.object/2`, `fetch/3`, `page/4`, and so on directly.

`run(args, context)` receives the already-validated string-keyed argument map and a `McEmcomm.MCP.Context` (the caller's `Accounts.Scope`, the token's granted scopes, client id, token id). It returns `{:ok, map}` (the `structuredContent`) or `{:error, reason}` where `reason` may be a string, an `Ecto.Changeset`, or an atom. The context is built fresh per request and carries nothing between requests.

## Recipe

### 1. Create the module

Add `lib/mc_emcomm/mcp/tools/<tool_name>.ex` as `McEmcomm.MCP.Tools.<ToolName>` with `@moduledoc false` and `use McEmcomm.MCP.Tool`. `ListOps` and `CreateOp` are the canonical read and write examples.

A minimal read tool, following `ListOps`:

```elixir
defmodule McEmcomm.MCP.Tools.ListOps do
  @moduledoc false
  use McEmcomm.MCP.Tool

  alias McEmcomm.MCP.Tool
  alias McEmcomm.MCP.Tools.Present
  alias McEmcomm.OAuth.Scopes
  alias McEmcomm.Operations

  @impl true
  def name, do: "list_ops"
  @impl true
  def title, do: "List operations"
  @impl true
  def description, do: "Lists operations ..., newest start first, optionally by visibility."

  @impl true
  def input_schema do
    Schemas.object(%{
      "visibility" => Schemas.string("Filter by visibility.", enum: ~w(public members)),
      "cursor" => Schemas.cursor()
    })
  end

  @impl true
  def output_schema, do: Schemas.page(Schemas.operation_summary(), "operations")
  @impl true
  def annotations, do: Tool.read_only()
  @impl true
  def required_scope, do: Scopes.operations()
  @impl true
  def required_role, do: :member

  @impl true
  def run(args, _context) do
    visibility = args["visibility"] && String.to_existing_atom(args["visibility"])

    Operations.list_operations(visibility: visibility)
    |> page(args["cursor"], "operations", &Present.operation_summary/1)
  end
end
```

Write descriptions for a model reader: say what the tool does, who may use it ("administrators only"), and any non-obvious rule (for example `create_op` explains the single-location naming rule; `delete_op` says "Cannot be undone").

### 2. Define input and output schemas with `Schemas`

Build both schemas from `McEmcomm.MCP.Schemas` helpers so the same record is described identically everywhere: `object/2` (properties, required list; always `additionalProperties: false`), `string/2` (with `:min`, `:max`, `:enum`), `id/1`, `datetime/1`, `point/0`, `array/2`, `cursor/0`, and `no_arguments/0` for argument-less tools. Reuse record schemas such as `operation/0`, `operation_summary/0`, `member_summary/0`, and `asset/0`. When a record is new, add a schema fragment to `Schemas` and a matching serializer function to `Present`, and keep them in lockstep.

Constraints that matter when authoring schemas:

- **Validation is a hand-rolled subset** (`McEmcomm.MCP.Schema`): `type`, `anyOf`, `enum`, `const`, `required`, `properties`, `additionalProperties: false`, `items`, `minimum`, `maximum`, `minLength`, `maxLength`, `minItems`, `maxItems`. Other keywords like `format` and `description` are documentation only, so `format: date-time` does not validate; parse dates in `run/2` (see `parse_datetime/2`, `parse_date/2`). Do not use a keyword outside the subset expecting it to be enforced. A new dependency for full JSON Schema is not approved except `jsv`.
- **Nullable values use `anyOf`** (`Schemas.nullable/2`, `nullable_string/1`, `nullable_datetime/1`, `nullable_point/0`), never `type: [..., "null"]`, which several MCP clients mis-read and the Inspector's `--strict` check flags.
- **Output schemas are enforced.** Every key the serializer emits that the schema marks `required` must be present, and unknown keys are rejected because of `additionalProperties: false`. A mismatch becomes an `isError` result telling the user it is a server bug.
- Constrain enums (status, visibility, kind, response) in the schema rather than in prose, and take limits from the domain where one exists (`rsvp_op` uses `OperationRsvp.note_max_length()`).

### 3. Pick scope and role

Scope names the API *area*; role names the *tier* the live account must hold. Both are declared on the tool.

| Area | `required_scope/0` | Typical role |
|---|---|---|
| Net logger, own profile, directory, equipment and catalog reads | `Scopes.member()` | `:member` |
| Operations reads, RSVP, own attendance | `Scopes.operations()` | `:member`; operation writes use `:admin` |
| Membership administration and catalog/equipment writes | `Scopes.membership()` | `:admin` |

`:pending` also admits a member waiting for approval and is only for the caller's own profile (with `own_profile(context)` from `Support`); `:member` means an approved member **or** an admin; `:admin` means `Scope.admin?/1` is true, either through the `users.is_admin` flag or through a held position that grants admin. Use `Scopes.*` helpers, not string literals. Tools that need the caller's own member record (nets, RSVP, attendance, profile) call `approved_member(context)` in `run/2`; an admin without a profile gets an actionable message instead of a crash. If a read tool exposes a more privileged variant through an argument (as `search_members` does with `status`), the context-level gate lives in `run/2` using `context.scopes` and `Scope.admin?/1`, because the registry only checks the tool's single declared scope. Keep that to the minimal case.

### 4. Set annotation hints

`annotations/0` returns one of the helpers on `McEmcomm.MCP.Tool`:

| Helper | Use for | Resulting hints |
|---|---|---|
| `Tool.read_only()` | every read tool | `readOnlyHint` true, `destructiveHint` false, `idempotentHint` true |
| `Tool.write()` | creates and non-idempotent updates | `readOnlyHint` false, destructive/idempotent false by default |
| `Tool.write(idempotent: true)` | updates and upserts that converge (`update_op`, `rsvp_op`) | `idempotentHint` true |
| `Tool.write(destructive: true, idempotent: true)` | deletions (`delete_op`) | `destructiveHint` true |

`openWorldHint` is always false. `Tool.definition/1` adds the tool's `title` to the annotations, so do not set it yourself. Hints must be accurate; clients use them to decide when to ask for confirmation.

### 5. Implement `run/2` over the context

Compose context calls with `with`, using the `Support` helpers:

- `fetch(id, &Context.get_x/1, "Noun")` for a uniform "`Noun 12 was not found.`" or "`Noun id must be an integer.`" answer. Use a non-raising getter.
- `fetch_checkin(net, id)`, `fetch_attachment(operation, id)`, and `fetch_location(operation, id)` find a child among those of a net or operation that is already loaded. An id that belongs to another net or operation is refused, so use these instead of looking the child up by id alone.
- `take_attrs(args, ~w(title description ...))` copies only present keys, which is how partial updates ("only the fields given change") work.
- `parse_datetime/2`, `parse_date/2`, and `to_point/1` coerce wire values to `DateTime`, `Date`, and `%Geo.Point{}` (SRID 4326, longitude first).
- Set ownership from the context (`created_by_id` comes from `context.scope.user.id`), never from an argument.
- Re-read after writing when the output includes associations (`create_op` returns `Present.operation(Operations.get_operation!(op.id))`).
- Return the context's `{:error, changeset}` or error atom unchanged. `Support.format_error/1` turns changesets into "Validation failed: field message; ..." and known atoms (`:illegal_transition`, `:ended`, `:not_approved`, `:not_correctable`, `:position_held`, `:operation_ended`, `:not_started`, `:not_on_net`) into one actionable sentence. If your context introduces a new error atom a model should act on, add a clause there; otherwise it falls back to a generic "The request failed" message.

Because the schema subset has no `oneOf`, a rule such as "exactly one of these arguments" has to be enforced in `run/2`. `nearest_stations` declares `net_id`, `operation_id`, `location_id`, `default_location_id` and `point` as optional properties, then takes whichever are present with `Map.take/2`: exactly one of `net_id` or `operation_id`, and, with a net, exactly one of the three places; with an operation, only its `location_id`. Anything else is answered with a sentence saying what to give. It resolves a net's named place through `Net.nearest_target/2`, refuses an ended net, ranks an operation through `Net.nearest_for_operation/3`, bounds `limit` in the schema (1 to 50, default 10), and shapes the result with `Present`. Write the description so the model knows these rules.

Rules that two tools share go in one module beside them. `McEmcomm.MCP.Tools.CheckinLocation.ref/2` resolves the `location` name for `add_checkin` and `edit_checkin`, and `McEmcomm.MCP.Tools.Waypoints.read/1` reads a GPX attachment's waypoints for `list_op_waypoints` and `import_op_waypoints`.

A tool may also be deliberately stricter than the website when SPEC.md §28 says so. The leadership position tools are the example: `McEmcomm.MCP.Tools.Positions` holds the attributes they may write (`grants_admin` is left out, so the input schema rejects it) and `fetch_for_holder_change/1` and `fetch_for_deletion/1`, which refuse a position that grants administrator access and name the page to use instead. Put such a rule in one shared module, and test each refusal in its own test, because the registry-wide denial tests only cover role and scope.

Do not rescue exceptions in the tool. The registry catches any raise, logs it with a stack trace, and returns a generic "failed unexpectedly" tool error without internal detail.

### 6. Paginate list tools

List tools take `"cursor" => Schemas.cursor()` and return `Schemas.page(item_schema, key)`, which is `{key => [...], "next_cursor" => string | null}`. In `run/2` pipe the full, **deterministically ordered** list through `Support.page/4`, which calls `McEmcomm.MCP.Cursor.paginate/3`.

- Cursors are opaque (URL-safe base64 of `offset:N`) and 50 items per page (`Cursor.page_size/0`). An unparseable cursor becomes a tool error telling the model to start again; the same cursor error on `tools/list` is a protocol error (`-32602`).
- Ordering must be stable across requests, since a cursor is just an offset. Sort in the context query.
- For large sets paged in SQL, `search_members` shows the alternative: it decodes the cursor with `Cursor.decode/1`, requires it to be a multiple of the page size, and returns a `total_count` through a custom page schema (`Schemas.directory_page/0`).
- Ids returned by list tools must be the ids other tools accept.

### 7. Register the tool, mindful of order

Add the module to the `@tools` list in `McEmcomm.MCP.Tools.Registry`, inside the group comment that matches its scope. The list order **is** the `tools/list` order and is deliberately stable: clients cache the list (`ttlMs` 300000, `cacheScope` public) and LLM prompt caches key on it. Place the tool within its area and leave the order of the existing entries alone; reordering them changes the advertised catalog for every client. `tools/list` is itself paginated through `Cursor`. The catalog is past 50 tools, so it has two pages, and a test or script that lists the tools must follow `nextCursor`.

Nothing else wires a tool up: lookup by name, listing, the call pipeline, and telemetry all derive from `@tools`.

## What the registry does on `tools/call`

You do not implement any of this, but it determines what your tool can assume.

```mermaid
flowchart TD
  A["tools/call name and arguments"] --> B{"tool exists?"}
  B -- no --> E1["protocol error: unknown tool"]
  B -- yes --> C{"token carries required_scope?"}
  C -- no, role could hold it --> E2["403 insufficient_scope step-up"]
  C -- no, role can never hold it --> D
  C -- yes --> D{"live role matches required_role?"}
  D -- no --> E3["isError result"]
  D -- yes --> F{"arguments valid against inputSchema?"}
  F -- no --> E3
  F -- yes --> G["run args and context"]
  G -- error --> E3
  G -- ok --> H{"structuredContent valid against outputSchema?"}
  H -- no --> E3
  H -- yes --> I["content text plus structuredContent, isError false"]
```

Registry pipeline: scope is checked first, then role, then input schema, then `run/2`, then output schema.

Consequences for tool authors:

- By the time `run/2` executes, the live role and input schema have passed, and the account is an approved member or admin. Argument types, required fields, enums, and bounds are guaranteed by the schema (this is why `ListOps` can call `String.to_existing_atom/1` on a schema-validated enum).
- Role denial happens before any lookup, so a tool never leaks whether a record exists to an unauthorized caller. Do not reorder checks inside the tool.
- A scope the role can never hold is treated as a normal tool error rather than a step-up, so clients do not loop through re-authorization they cannot satisfy.
- Anything the model can act on should be an `isError: true` result with one actionable sentence, not a raise.
- Each call is wrapped in a `[:mc_emcomm, :mcp, :tool]` telemetry span with `tool`, `user_id`, and `outcome`.

## Tests and spec updates

Add tests in the same change.

1. **Tool behavior** in `test/mc_emcomm/mcp/tools_test.exs`, or in a file for the feature beside it (`net_checkin_tools_test.exs`, `waypoint_tools_test.exs`). These drive `Registry.call/3` directly with a `%Context{}` built from a real user (`Scope.for_user/1`, scopes from `Scopes.permitted_for/1`), using `call!/3` (asserts `isError: false` and returns `structuredContent`) and `error!/3` (asserts `isError: true` and returns the text). Cover the happy path, a not-found id, a business-rule refusal, an `admin` denial for member contexts on admin tools, and, for list tools, cursor paging past 50 items. `nearest_stations` is a good model for a tool with argument rules: its tests cover ranking from a catalog location and from a raw point, the `unlocated_count`, and refusals for zero or several targets, a foreign-operation location, unknown ids, and an ended net. Because calls go through the registry, output-schema conformance is checked for free.
2. **Catalog-wide guards already apply** to your tool once it is registered: every tool but the own-profile ones denies a pending member with an "approved member" or "administrator" message, every `:admin` tool denies an approved member holding every scope, every declared scope is one the server issues, names are at most 30 characters, and names are unique. These guards call each tool with `%{}`, so role denial must come before argument validation, which the registry guarantees.
3. **Scope step-up** coverage lives in the "scope enforcement" tests; add a case only if your tool introduces new scope behavior.
4. **Transport and list shape** in `test/mc_emcomm_web/mcp/transport_test.exs` assert that `tools/list`, read over all its pages, equals `Registry.all()` order and that every tool has a title, both schemas of type `object`, and boolean `readOnlyHint`/`destructiveHint`/`idempotentHint`. Use `McEmcommWeb.MCPHelpers` (`call_tool/4`, `list_tools/3`, `structured/1`, `tool_error/1`) only when you need to exercise the HTTP path with a bearer token; it builds the `MCP-Protocol-Version`, `Mcp-Method`, `Mcp-Name`, and `_meta` envelope for you.
5. **Catalog** in `test/mc_emcomm/mcp/tool_catalog_test.exs`: add the tool's name under its scope and role, as a read, a write or a destructive write. The test fails until you do, and that line is what a reviewer checks.
6. If you added a pagination helper or schema keyword, extend `cursor_test.exs` or `schema_test.exs` respectively.

`SPEC.md` §28 holds the conventions and what the connector deliberately leaves out, not a list of tools. Edit it when one of those changes, for example when a tool closes an item under "Pending". If the tool changes what the connector can do for a given tier, also reflect it in the scope description in `McEmcomm.OAuth.Scopes` (shown on the consent screen) and the "Tools mirror the web UI" note in `CONTRIBUTING.md` when relevant.

## Changing an existing tool

- **Renaming or removing** a tool breaks clients that cached the list or hard-coded the name; prefer adding a new tool and retiring the old one deliberately (the directory tool was renamed from `list_members` to `search_members` as a conscious change recorded in the spec).
- **Tightening an input schema** (new required field, narrower enum) is a breaking change for existing callers; loosening is safe.
- **Adding output fields** requires updating both `Schemas` and `Present`; every other tool that shares the fragment (for example `operation/0` is used by `create_op`, `update_op`, `get_op`) changes with it.
- **Changing scope or role** alters which tokens and accounts can call it; update `tool_catalog_test.exs`, and remember existing tokens hold scopes fixed at issuance.
- Any edit to registry order changes the `tools/list` result clients have cached for up to five minutes.

## Manual verification

Use the `test-mcp-connector` skill with the dev server running (the connector is always on). Its `scripts/mcp.sh` mints a token for a seeded account through the server, so no browser sign-in is needed:

1. `mcp.sh login`, then `mcp.sh call <tool> '{...}'` as an account that may use the tool.
2. `mcp.sh login member1@monroecountyemcomm.org` and the same call, to see the refusal for a tool that only administrators may use. The tool list is the same for everyone.
3. `mcp.sh inspect --method tools/list --strict --format json` runs the MCP Inspector with the same token and exits 6 when a schema is not portable.
4. `mcp.sh logout`, which revokes the token.

The server recompiles changed code on the next request. See [Testing the MCP and OAuth Layer](../testing/mcp-testing.md). The `add-mcp-tool` skill is the short form of this page and names what is easily missed (see [Agent Skills](agent-skills.md)).
