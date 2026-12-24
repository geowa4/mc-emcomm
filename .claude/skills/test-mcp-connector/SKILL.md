---
name: test-mcp-connector
description: Call the local MCP connector at /mcp as a seeded member, without a browser. Use to try an MCP tool after changing it, to check what a member or an administrator may call, to run the net smoke test, or to debug a 401, 403, or -320xx error from /mcp.
---

# Test the MCP connector

`scripts/mcp.sh` in this skill's directory mints a token through the running
development server and calls `/mcp` with it. It keeps the token in a private
file and never prints it; do not print it either. SPEC.md §28 is the
specification.

This is for trying the connector by hand. Behaviour that must stay true belongs
in ExUnit (`test/mc_emcomm/mcp/`, `test/mc_emcomm_web/mcp/`).

The server must be running (`mix dev.server`). `curl -s
localhost:4000/healthz/ready` answers `ready`. Set `MCP_ORIGIN` if it is on
another port.

## Call a tool

```sh
mcp=.claude/skills/test-mcp-connector/scripts/mcp.sh
$mcp login                    # the seeded administrator
$mcp tools                    # every tool name
$mcp call list_active_nets
$mcp call list_ops '{"visibility":"public"}'
$mcp logout
```

`call` prints `structuredContent`. On an error it prints the message and exits 1.
A token lives 15 minutes and is not refreshed: log out and in again.

To see what a member without administrator rights gets, use
`$mcp login member1@monroecountyemcomm.org`. The tool list is the same for
everyone; the refusal comes when a tool is called.

## Smoke test

```sh
net=$($mcp call start_net '{"name":"MCP smoke test","aprs_keyword":"mcpsmoke7731"}' | jq .id)
$mcp call add_checkin "{\"net_id\":$net,\"call_sign\":\"W2ABC\",\"location\":\"none\",\"idempotency_key\":\"k1\"}"
$mcp call list_net_checkins "{\"net_id\":$net}"
$mcp call end_net "{\"net_id\":$net}"
```

The roster holds the caller, checked in by `start_net`, and W2ABC. Repeating
`add_checkin` with the same key returns the same check-in id. Keep the keyword
improbable: while the net is on the air, the development server listens to live
APRS traffic, and a real station that beacons the word is checked in.

## Clean up

End every net you started and undo other records you created. An ended net stays
in the development database; there is no tool to delete one. Then run
`$mcp logout`, which revokes the token and deletes its files.

## Read an error

| Answer | Meaning |
| --- | --- |
| `tool error: …` | The call arrived and was refused: role, arguments, or a business rule. The sentence says which. |
| 401 with `error="invalid_token"` | The token expired, was revoked, or was issued for another resource URL. |
| 401 without it | No token was sent. |
| 403 `insufficient_scope` | The role may hold the scope, but this token does not carry it. |
| 403 with `-32600` | The `Origin` header is not allowed. |
| 400 with `-32022` | `MCP-Protocol-Version` is missing or is not 2026-07-28. |
| 400 with `-32020` | `Mcp-Method`, `Mcp-Name`, or the version in `_meta` is missing or disagrees with the body. |
| 400 with `-32602` | Unknown tool, or no `_meta` protocol version. |
| 404 with `-32601` | Unknown method. There is no `initialize` or `ping`. |
| 429 | Rate limited; `Retry-After` says for how long. |
| `failed unexpectedly`, or `failed its own output schema` | A bug in the tool. The server log has the detail. |

## Send a request by hand

To test the transport itself, send what the script sends. `Mcp-Name` is required
on `tools/call` only.

```sh
curl -si localhost:4000/mcp -H @"${TMPDIR:-/tmp}/mc-emcomm-mcp-$(id -u)/header" \
  -H 'Content-Type: application/json' -H 'MCP-Protocol-Version: 2026-07-28' \
  -H 'Mcp-Method: tools/call' -H 'Mcp-Name: list_active_nets' \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"list_active_nets","arguments":{},"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{}}}}'
```

## Mint a token without the script

`login` uses Tidewave's `project_eval`. In that tool, or in the IEx session the
server runs in (`iex -S mix phx.server`), the same thing is below. It writes the
file the script and the request above read, and shows only the family id. A
separate `iex -S mix` fails beside a running server, because both bind the
metrics port.

```elixir
alias McEmcomm.{Accounts, OAuth, Repo}
user = Accounts.get_user_by_email("admin@monroecountyemcomm.org")
scopes = OAuth.Scopes.permitted_for(Accounts.Scope.for_user(user))
{:ok, t} = OAuth.Tokens.issue(user, "local-test", scopes, OAuth.resource_url()); :ok
dir = Path.join(System.tmp_dir!(), "mc-emcomm-mcp-" <> String.trim(elem(System.cmd("id", ["-u"]), 0)))
File.mkdir_p!(dir); File.chmod!(dir, 0o700)
File.write!(Path.join(dir, "header"), "Authorization: Bearer #{t.access_token}\n")
%{family_id: family} = Repo.get_by!(OAuth.Token, hashed_token: OAuth.hash(t.access_token))
File.write!(Path.join(dir, "family"), family)
family
```

To test a missing scope, issue fewer: `["emcomm:member"]` and then
`call list_ops` gives the 403.

## MCP Inspector

A real client, useful for checking schemas. It runs through `npx` and needs a
current Node (the one in `mise.toml` works).

```sh
$mcp inspect --method tools/list --strict --format json >/dev/null   # exit 6: a schema is not portable
$mcp inspect --method tools/call --tool-name add_checkin \
  --tool-args-json '{"net_id":1,"call_sign":"W2ABC","idempotency_key":"k1"}' --format json
```

To test the OAuth sign-in as well, the user has to log in and approve in a
browser. Save this as `mcp-catalog.json` outside the repository; without
`protocolEra` the Inspector sends `initialize` and gets `-32022`:

```json
{"mcpServers": {"mc-emcomm": {"type": "http", "url": "http://localhost:4000/mcp", "protocolEra": "modern"}}}
```

```sh
npx @modelcontextprotocol/inspector --catalog mcp-catalog.json --server mc-emcomm   # web client
npx @modelcontextprotocol/inspector --cli --catalog mcp-catalog.json --server mc-emcomm \
  --method tools/list --format json                                                 # prints the URL to open
```

After that, add `--stored-auth-only` to reuse the stored token without a browser.
