---
name: add-mcp-tool
description: Add or change a tool on the MCP connector. Use when exposing a feature to Claude through /mcp, or when changing a tool's name, arguments, output, scope, or role.
---

# Add or change an MCP tool

Follow `openwiki/workflows/adding-an-mcp-tool.md`: the module, schemas, scope and
role, hints, pagination, registration, and tests. It is generated, so trust the
code where they disagree, and do not edit it.

Before writing, read SPEC.md §28. It lists what the connector leaves out on
purpose and what is pending, and says which member data must never be returned. A
tool never shows or allows more than the same account gets on the website. If the
request needs that, stop and say so.

## Do not miss

- **Existing first.** Look in `McEmcomm.MCP.Tools.Registry` for a tool to extend.
  Put new business rules in the context, where the website uses them too.
- **`test/mc_emcomm/mcp/tool_catalog_test.exs`** fails until the tool is written
  down under its scope, role, and effect. Decide that line from SPEC.md §3 rather
  than copying what the module declares.
- **A denial test for each gate** (SPEC.md §18). The shared tests in
  `tools_test.exs` cover the declared role for every registered tool. Any check
  inside `run/2` needs its own test: an argument only administrators may use, a
  missing member profile, a refusal by the context.
- **SPEC.md §28 in the same change** if the tool closes something under "Pending"
  or changes a convention.
- **Compatibility.** Claude connections cache the tool list for five minutes and
  people build on names and arguments. Renaming, removing, or tightening one is a
  breaking change: confirm it with the user.

## Check it

1. `mix test test/mc_emcomm/mcp test/mc_emcomm_web/mcp`
2. With the `test-mcp-connector` skill, against the running server: call the tool
   as an account that may use it, call it as one that may not, and run the
   Inspector's `--strict` schema check. The server recompiles changed code on the
   next request.
3. `mix precommit`
