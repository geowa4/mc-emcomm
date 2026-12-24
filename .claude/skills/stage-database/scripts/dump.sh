#!/usr/bin/env bash
# Dumps the stage database to a local file, outside the repository.
#   dump.sh FILE [pg_dump option...]
# The droplet's pg_dump is older than the server and refuses it, so this runs
# the pg_dump of the development image here, through an SSH tunnel.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/common.sh"

file=${1:?usage: dump.sh FILE [pg_dump option...]}
shift
repo=$(git -C "$here" rev-parse --show-toplevel)
dir=$(cd "$(dirname "$file")" && pwd -P)
file="$dir/$(basename "$file")"
case "$file" in "$repo"/*) die "the dump holds member PII; write it outside $repo" ;; esac
[ ! -e "$file" ] || die "$file already exists"
image=$(grep -ohE 'postgis/postgis:[0-9][A-Za-z0-9.-]*' "$repo"/dev/mix/podman.ex "$repo"/dev/mix/tasks/podman.up.ex | head -n 1)
[ -n "$image" ] || die "no postgis image found in dev/mix"

url=$(on_stage "sed -n 's/^DATABASE_URL=//p' /etc/mc-emcomm/app.env")
# shellcheck disable=SC2034  # read by pg_env
DATABASE_URL=$url DATABASE_CA_CERT_FILE=/tmp/ca.crt
eval "$PG_ENV"
pg_env
unset url DATABASE_URL

work=$(mktemp -d)
port=$((20000 + RANDOM % 20000))
ssh -f -N -M -S "$work/ssh" -o BatchMode=yes -o ExitOnForwardFailure=yes \
  -L "127.0.0.1:$port:$PGHOST:$PGPORT" "root@$(stage_host)"
trap 'ssh -S "$work/ssh" -O exit stage 2>/dev/null || true; rm -rf "$work"' EXIT

umask 077
# The password and the CA certificate travel on stdin. PGHOST stays the real
# name, so the certificate is verified; PGHOSTADDR points at the tunnel.
if ! { printf '%s\n' "$PGPASSWORD"; on_stage cat /etc/mc-emcomm/ca-certificate.crt; } |
  podman run --rm -i --platform linux/amd64 --entrypoint sh "docker.io/$image" -c '
    IFS= read -r PGPASSWORD; cat > /tmp/ca.crt
    PGHOSTADDR=$(getent ahostsv4 host.containers.internal | awk "NR == 1 { print \$1 }")
    export PGPASSWORD PGHOSTADDR PGHOST="$1" PGPORT="$2" PGUSER="$3" PGDATABASE="$4"
    export PGSSLMODE=verify-full PGSSLROOTCERT=/tmp/ca.crt
    shift 4
    exec pg_dump --format=custom --no-owner "$@"
  ' sh "$PGHOST" "$port" "$PGUSER" "$PGDATABASE" "$@" > "$file"; then
  rm -f "$file"
  die "pg_dump failed; no file was kept"
fi
ls -l "$file"
