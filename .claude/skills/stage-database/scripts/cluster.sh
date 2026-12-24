#!/usr/bin/env bash
# Lists the PostgreSQL clusters and marks the one stage uses. Read-only.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/common.sh"

used=$(on_stage "sed -nE 's#^DATABASE_URL=.*@([^:/]+).*#\\1#p' /etc/mc-emcomm/app.env")
[ -n "$used" ] || die "DATABASE_URL is not set on $DROPLET"

while read -r id name version status; do
  mark="not used by stage"
  [ "$(private_host "$id")" != "$used" ] || mark="USED BY STAGE"
  printf '%s  %s  PostgreSQL %s  %s  %s\n' "$id" "$name" "$version" "$status" "$mark"
done < <(doctl databases list --format ID,Name,Version,Status,Engine --no-header |
  awk '$5 == "pg" { print $1, $2, $3, $4 }')
