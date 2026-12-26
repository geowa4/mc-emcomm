#!/usr/bin/env bash
# Calls the local MCP connector as a seeded member. See ../SKILL.md.
#   mcp.sh login [EMAIL]      mint a token through the running server (default: the seeded admin)
#   mcp.sh discover           server/discover
#   mcp.sh tools              names in tools/list
#   mcp.sh call TOOL [JSON]   tools/call; prints structuredContent, exits 1 on an error
#   mcp.sh inspect ARGS...    run the MCP Inspector CLI with the same token (needs npx)
#   mcp.sh logout             revoke the token and delete its files
# MCP_ORIGIN (default http://localhost:4000) names the development server.
# The token is kept in a private file and never printed.
set -euo pipefail

origin="${MCP_ORIGIN:-http://localhost:4000}"
state="${TMPDIR:-/tmp}/mc-emcomm-mcp-$(id -u)"
version=2026-07-28

die() { echo "$*" >&2; exit 1; }

# eval_app CODE [ARG]: runs Elixir inside the development server (Tidewave).
eval_app() {
  local body text
  body=$(jq -nc --arg code "$1" --arg arg "${2:-}" '{jsonrpc: "2.0", id: 1, method: "tools/call",
    params: {name: "project_eval", arguments: {code: $code, arguments: [$arg]}}}')
  text=$(curl -sS "$origin/tidewave/mcp" -H 'Content-Type: application/json' -d "$body" |
    jq -r '.result.content[0].text // empty') || die "no development server at $origin"
  [ -n "$text" ] || die "Tidewave did not answer at $origin/tidewave/mcp"
  printf '%s\n' "$text"
}

# request METHOD PARAMS [NAME]: sends one message, prints the response body.
request() {
  local method=$1 params=$2 name=${3:-} headers status out
  [ -f "$state/header" ] || die "no token; run: $0 login"
  headers=(-H "@$state/header" -H 'Content-Type: application/json'
    -H "MCP-Protocol-Version: $version" -H "Mcp-Method: $method")
  [ -z "$name" ] || headers+=(-H "Mcp-Name: $name")
  out=$(jq -nc --arg m "$method" --arg v "$version" --argjson p "$params" '{jsonrpc: "2.0", id: 1, method: $m,
      params: ($p + {_meta: {"io.modelcontextprotocol/protocolVersion": $v,
                             "io.modelcontextprotocol/clientCapabilities": {}}})}' |
    curl -sS -D "$state/response" -w '\n%{http_code}' "${headers[@]}" --data-binary @- "$origin/mcp")
  status=${out##*$'\n'}
  if [ "$status" != 200 ]; then
    echo "HTTP $status" >&2
    grep -iE '^(www-authenticate|retry-after):' "$state/response" >&2 || true
    printf '%s\n' "${out%$'\n'*}" >&2
    return 1
  fi
  printf '%s\n' "${out%$'\n'*}"
}

login() {
  local email=${1:-admin@monroecountyemcomm.org} text
  [ ! -f "$state/header" ] || die "already logged in; run: $0 logout"
  # shellcheck disable=SC2016
  text=$(eval_app '
    alias McEmcomm.{Accounts, OAuth, Repo}
    [email] = arguments
    with %{} = user <- Accounts.get_user_by_email(email),
         [_ | _] = scopes <- OAuth.Scopes.permitted_for(Accounts.Scope.for_user(user)) do
      {:ok, t} = OAuth.Tokens.issue(user, "local-test", scopes, OAuth.resource_url())
      %{family_id: family} = Repo.get_by!(OAuth.Token, hashed_token: OAuth.hash(t.access_token))
      IO.puts("minted #{t.access_token} #{family} #{t.scope}")
    else
      nil -> IO.puts("refused: no such user")
      [] -> IO.puts("refused: the account may hold no scope")
    end' "$email")
  local token family scopes
  read -r token family scopes < <(sed -n 's/^minted //p' <<<"$text") ||
    die "$(grep -m1 '^refused' <<<"$text" || echo "could not mint a token")"
  (umask 077 && mkdir -p "$state" &&
    printf 'Authorization: Bearer %s\n' "$token" >"$state/header" && echo "$family" >"$state/family")
  echo "logged in as $email with $scopes"
}

logout() {
  [ -f "$state/family" ] || die "not logged in"
  local result
  result=$(eval_app 'McEmcomm.OAuth.Tokens.revoke_family(hd(arguments))' "$(cat "$state/family")")
  [ "$result" = ":ok" ] || die "could not revoke the token: $result"
  rm -f "$state/header" "$state/family" "$state/response" "$state/inspector.json"
  rmdir "$state"
  echo "revoked"
}

# The Inspector's default protocol era is refused by this server, hence "modern".
inspect() {
  [ -f "$state/header" ] || die "no token; run: $0 login"
  (umask 077 && sed 's/^Authorization: //' "$state/header" | jq -R --arg url "$origin/mcp" '{mcpServers:
    {"mc-emcomm": {type: "http", url: $url, protocolEra: "modern", headers: {Authorization: .}}}}' \
    >"$state/inspector.json")
  npx -y @modelcontextprotocol/inspector --cli --config "$state/inspector.json" --server mc-emcomm "$@"
}

case "${1:-}" in
  login) login "${2:-}" ;;
  logout) logout ;;
  inspect) shift; inspect "$@" ;;
  discover) request server/discover '{}' | jq .result ;;
  tools)
    params='{}'
    while [ -n "$params" ]; do
      response=$(request tools/list "$params")
      jq -r '.result.tools[].name' <<<"$response"
      params=$(jq -c '.result.nextCursor // empty | {cursor: .}' <<<"$response")
    done
    ;;
  call)
    tool=${2:?usage: mcp.sh call TOOL [JSON]}
    arguments=${3:-'{}'}
    params=$(jq -nc --arg n "$tool" --argjson a "$arguments" '{name: $n, arguments: $a}')
    response=$(request tools/call "$params" "$tool")
    if [ "$(jq .result.isError <<<"$response")" = true ]; then
      jq -r '"tool error: " + .result.content[0].text' <<<"$response" >&2
      exit 1
    fi
    jq .result.structuredContent <<<"$response"
    ;;
  *) sed -n '3,8s/^# *//p' "$0" >&2; exit 2 ;;
esac
