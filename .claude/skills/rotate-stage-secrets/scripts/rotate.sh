#!/usr/bin/env bash
# Replaces one stage credential in /etc/mc-emcomm/app.env and restarts the app.
#
#   rotate.sh check                 read-only: what the other commands would touch
#   rotate.sh database              reset the mc_emcomm password and install it
#   rotate.sh database --no-reset   install the current password (recovery)
#   rotate.sh spaces                new Spaces key, install it, delete the old one
#   rotate.sh mcp-client            new secret for the static MCP client
#   rotate.sh set NAME...           type values at a hidden prompt (run by a person)
#   rotate.sh set MAIL_FROM=ADDR    the one value that is not a secret
#
# Secret values stay in shell variables and pipes. They are never printed, passed
# as an argument, or written to a local file. Here-strings are avoided for them,
# because older versions of bash back those with a temporary file.
#
# Environment: STAGE_NAME (default mc-emcomm-stage), DB_CLUSTER (default
# STAGE_NAME-db), STAGE_URL (default https://stage.monroecountyemcomm.org),
# READY_TIMEOUT (seconds, default 120).
set -euo pipefail
set +x

STAGE_NAME="${STAGE_NAME:-mc-emcomm-stage}"
DB_CLUSTER="${DB_CLUSTER:-$STAGE_NAME-db}"
STAGE_URL="${STAGE_URL:-https://stage.monroecountyemcomm.org}"
READY_TIMEOUT="${READY_TIMEOUT:-120}"
DB_USER=mc_emcomm

log() { printf '==> %s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }
usage() { sed -n '2,/^set -euo/{/^#/s/^# \{0,1\}//p;}' "${BASH_SOURCE[0]}"; }

ctl_dir=
new_key_id=
cleanup() {
  status=$?
  if [ -n "$new_key_id" ]; then
    echo "removing the Spaces key that was not installed" >&2
    delete_key "$new_key_id" || echo "delete Spaces key $new_key_id by hand" >&2
  fi
  if [ -n "$ctl_dir" ]; then
    ssh -o ControlPath="$ctl_dir/c" -O exit "root@$host" >/dev/null 2>&1 || true
    rm -rf "$ctl_dir"
  fi
  exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

# One connection, opened before anything changes and reused, so no SSH key
# prompt falls between a reset and the restart.
connect() {
  host=$(doctl compute droplet get "$STAGE_NAME" --format PublicIPv4 --no-header)
  [ -n "$host" ] || die "no droplet named $STAGE_NAME"
  ctl_dir=$(mktemp -d /tmp/rotate.XXXXXX)
  remote true || die "cannot reach root@$host over SSH"
  remote 'test -s /etc/mc-emcomm/app.env' || die "app.env is missing on $host (provision.sh)"
  if remote 'pgrep -f "[d]eploy/do/deploy.sh" >/dev/null'; then
    die "a deploy is running on $host; it writes app.env too, so wait for it"
  fi
}

remote() {
  ssh -o BatchMode=yes -o ConnectTimeout=10 -o ControlMaster=auto \
    -o ControlPath="$ctl_dir/c" -o ControlPersist=600 "root@$host" "$@"
}

# env_value NAME: a value from app.env. Only for names that are not secrets.
env_value() { remote "sed -n 's/^$1=//p' /etc/mc-emcomm/app.env" </dev/null; }

# Runs on the droplet. Reads NAME=VALUE lines and a final END line from stdin,
# so a connection cut short changes nothing, then swaps the file in one rename.
# shellcheck disable=SC2016 # expanded on the droplet
INSTALL='
set -euo pipefail
umask 077
f=/etc/mc-emcomm/app.env
tmp=$(mktemp "$f.XXXXXX")
trap '\''rm -f "$tmp" "$tmp.next"'\'' EXIT
cat "$f" > "$tmp"
complete=
while IFS= read -r line; do
  if [ "$line" = END ]; then complete=yes; break; fi
  name=${line%%=*}
  { grep -v "^$name=" "$tmp" || true; } > "$tmp.next"
  printf "%s\n" "$line" >> "$tmp.next"
  mv "$tmp.next" "$tmp"
done
[ -n "$complete" ] || { echo "input was cut short; app.env is unchanged" >&2; exit 1; }
chown root:root "$tmp"
chmod 0600 "$tmp"
mv "$tmp" "$f"
systemctl restart app
'

# install_lines: NAME=VALUE lines on stdin -> app.env, then restart. app.env is
# read by systemd and by a shell, unquoted, so only characters plain in both pass.
install_lines() {
  local line lines=
  while IFS= read -r line; do
    [[ "$line" =~ ^[A-Z][A-Z0-9_]*=[A-Za-z0-9._~%:/@+=-]+$ ]] ||
      die "${line%%=*}: the value is empty or has a character app.env cannot hold; nothing was written"
    lines+="$line"$'\n'
  done
  [ -n "$lines" ] || die "no values to install"
  printf '%sEND\n' "$lines" | remote "$INSTALL"
}

wait_ready() {
  local deadline=$((SECONDS + READY_TIMEOUT))
  log "waiting for $STAGE_URL/healthz/ready"
  while [ "$SECONDS" -lt "$deadline" ]; do
    if [ "$(curl -s -m 5 "$STAGE_URL/healthz/ready" || true)" = ready ]; then
      log "ready"
      return 0
    fi
    sleep 2
  done
  return 1
}

not_ready() {
  die "the value is installed but the app is not ready after ${READY_TIMEOUT}s; $1"
}

## Database -------------------------------------------------------------------
find_database() {
  db_id=$(doctl databases list --format ID,Name --no-header |
    awk -v n="$DB_CLUSTER" '$2 == n { print $1 }')
  [ -n "$db_id" ] || die "no database cluster named $DB_CLUSTER"
  # The password is masked without --show.
  local conn
  conn=$(doctl databases connection "$db_id" --private -o json)
  db_host=$(printf %s "$conn" | jq -r .host)
  db_port=$(printf %s "$conn" | jq -r .port)

  # user, host:port, and database of the URL in use; the password is dropped on
  # the droplet.
  local current
  current=$(remote "sed -nE 's#^DATABASE_URL=ecto://([^:]*):[^@]*@([^/]*)/([^?]*).*#\\1 \\2 \\3#p' /etc/mc-emcomm/app.env" </dev/null)
  read -r cur_user cur_host db_name < <(printf '%s\n' "$current") || true
  [ "${cur_user:-}" = "$DB_USER" ] || die "DATABASE_URL does not use the $DB_USER user"
  [ "${cur_host:-}" = "$db_host:$db_port" ] ||
    die "the app uses ${cur_host:-an unknown host}, not $DB_CLUSTER ($db_host:$db_port); set DB_CLUSTER"
}

db_password() {
  doctl databases user get "$db_id" "$DB_USER" --show -o json | jq -r '.[0].password // empty'
}

rotate_database() {
  local reset=yes old new encoded
  case "${1:-}" in
    "") ;;
    --no-reset) reset= ;;
    *) die "unknown option $1" ;;
  esac
  connect
  find_database
  new=$(db_password)
  [ -n "$new" ] || die "could not read the $DB_USER password; nothing was changed"
  if [ -n "$reset" ]; then
    old=$new
    log "resetting $DB_USER on $DB_CLUSTER; new database connections fail until the restart"
    # Prints the user, so the output is dropped.
    doctl databases user reset "$db_id" "$DB_USER" >/dev/null ||
      die "the reset failed; if stage is not ready, run: rotate.sh database --no-reset"
    for _ in 1 2 3 4 5 6 7 8 9 10; do
      new=$(db_password || true)
      [ -n "$new" ] && [ "$new" != "$old" ] && break
      sleep 1
    done
    [ -n "$new" ] && [ "$new" != "$old" ] ||
      die "the password was reset but the new one did not appear; run: rotate.sh database --no-reset"
  fi
  encoded=$(printf %s "$new" | jq -sRr @uri)
  printf 'DATABASE_URL=ecto://%s:%s@%s:%s/%s\n' \
    "$DB_USER" "$encoded" "$db_host" "$db_port" "$db_name" | install_lines ||
    die "the password was not installed; run: rotate.sh database --no-reset"
  unset old new encoded
  log "installed DATABASE_URL and restarted the app"
  wait_ready || not_ready "run: rotate.sh database --no-reset"
}

## Spaces ---------------------------------------------------------------------
delete_key() { printf 'y\n' | doctl spaces keys delete "$1" >/dev/null; }

find_space() {
  old_key_id=$(env_value AWS_ACCESS_KEY_ID)
  bucket=$(env_value BUCKET_NAME)
  region=$(env_value AWS_REGION)
  endpoint=$(env_value AWS_ENDPOINT_URL_S3)
  [ -n "$old_key_id" ] && [ -n "$bucket" ] && [ -n "$region" ] && [ -n "$endpoint" ] ||
    die "app.env lacks a Spaces setting"
  key_name=$(doctl spaces keys list -o json |
    jq -r --arg id "$old_key_id" '.[] | select(.access_key == $id) | .name')
  [ -n "$key_name" ] || die "the Spaces key in app.env is not in this DigitalOcean account"
}

rotate_spaces() {
  local json id secret code=
  connect
  find_space
  log "creating a key for bucket $bucket"
  json=$(doctl spaces keys create "$key_name" \
    --grants "bucket=$bucket;permission=readwrite" -o json --show)
  id=$(printf %s "$json" | jq -r '[.. | objects | select(has("access_key"))][0].access_key // empty')
  secret=$(printf %s "$json" | jq -r '[.. | objects | select(has("access_key"))][0] | (.secret_key // .secret // empty)')
  unset json
  [ -n "$id" ] || die "no key came back; look for a stray $key_name in: doctl spaces keys list"
  new_key_id=$id # deleted on exit until it is installed
  [ -n "$secret" ] || die "the new key came back without its secret"

  log "checking the new key against the bucket"
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
    # curl reads the credentials from stdin (-K -).
    code=$(printf 'user = "%s:%s"\n' "$id" "$secret" |
      curl -s -m 10 -o /dev/null -w '%{http_code}' --aws-sigv4 "aws:amz:$region:s3" \
        -K - "$endpoint/$bucket?list-type=2&max-keys=1" || true)
    [ "$code" = 200 ] && break
    sleep 5
  done
  [ "$code" = 200 ] || die "the new key cannot list $bucket (HTTP $code); app.env is unchanged"

  # From here app.env may name the new key, so it must survive a failure.
  new_key_id=
  printf 'AWS_ACCESS_KEY_ID=%s\nAWS_SECRET_ACCESS_KEY=%s\n' "$id" "$secret" | install_lines ||
    die "installing key $id failed; see 'If it stopped halfway' in SKILL.md"
  unset secret
  log "installed the new key and restarted the app"
  wait_ready || not_ready "the old key $old_key_id still exists"
  [ "$(env_value AWS_ACCESS_KEY_ID)" = "$id" ] || die "app.env does not name the new key; the old one was kept"
  delete_key "$old_key_id" || die "the new key works; delete the old one by hand: $old_key_id"
  log "deleted the old key"
}

## Static MCP client ----------------------------------------------------------
rotate_mcp_client() {
  local id
  connect
  id=$(env_value MC_EMCOMM_MCP_STATIC_CLIENT_ID)
  if [ -z "$id" ]; then
    log "no static client is configured yet; creating one"
    id=$(openssl rand -hex 16)
  fi
  {
    printf 'MC_EMCOMM_MCP_STATIC_CLIENT_ID=%s\nMC_EMCOMM_MCP_STATIC_CLIENT_SECRET=' "$id"
    openssl rand -base64 32
  } | install_lines || die "the client was not installed; run it again"
  log "installed the client secret and restarted the app"
  wait_ready || not_ready "see journalctl -u app"
}

## Values a person enters -----------------------------------------------------
check_value() {
  case "$1" in
    RESEND_API_KEY) [[ "$2" == re_?* ]] || die "$1 starts with re_" ;;
    RESEND_WEBHOOK_SECRET) [[ "$2" == whsec_?* ]] || die "$1 starts with whsec_" ;;
    MAIL_FROM) [[ "$2" =~ ^[^[:space:]@\<\>]+@[^[:space:]@\<\>]+$ ]] ||
      die "$1 is a bare address, without a display name" ;;
    *) die "$1 is not set this way; see SKILL.md" ;;
  esac
}

set_values() {
  local arg name value lines=
  [ $# -gt 0 ] || die "usage: rotate.sh set NAME..."
  for arg in "$@"; do
    name=${arg%%=*}
    case "$name" in
      RESEND_API_KEY | RESEND_WEBHOOK_SECRET | MAIL_FROM) ;;
      *) die "$name is not set this way; see SKILL.md" ;;
    esac
    if [ "$arg" != "$name" ]; then
      [ "$name" = MAIL_FROM ] || die "do not pass $name as an argument; run: rotate.sh set $name"
      value=${arg#*=}
    else
      # The terminal itself, so that the value cannot come through an agent.
      { : </dev/tty; } 2>/dev/null || die "no terminal: a person runs this in their own terminal window"
      printf '%s (hidden): ' "$name" >/dev/tty
      IFS= read -rs value </dev/tty
      printf '\n' >/dev/tty
    fi
    check_value "$name" "$value"
    lines+="$name=$value"$'\n'
  done
  connect
  printf %s "$lines" | install_lines || die "nothing was installed; run it again"
  unset value lines
  log "installed $# value(s) and restarted the app"
  wait_ready || not_ready "see journalctl -u app"
}

check() {
  connect
  log "droplet $STAGE_NAME at $host; app is $(remote 'systemctl is-active app' </dev/null || true)"
  find_database
  log "database $db_name on $DB_CLUSTER as $DB_USER: matches app.env"
  find_space
  log "Spaces key $key_name for bucket $bucket: matches app.env"
  if [ -n "$(env_value MC_EMCOMM_MCP_STATIC_CLIENT_ID)" ]; then
    log "static MCP client: configured"
  else
    log "static MCP client: not configured"
  fi
  log "$STAGE_URL/healthz/ready: $(curl -s -m 5 "$STAGE_URL/healthz/ready" || true)"
}

command=${1:-}
[ $# -eq 0 ] || shift
case "$command" in
  -h | --help | help | "") usage; exit 0 ;;
esac
for tool in doctl jq ssh curl openssl; do
  command -v "$tool" >/dev/null || die "$tool is required"
done
case "$command" in
  check) check ;;
  database) rotate_database "$@" ;;
  spaces) rotate_spaces ;;
  mcp-client) rotate_mcp_client ;;
  set) set_values "$@" ;;
  *) die "unknown command $command (try --help)" ;;
esac
