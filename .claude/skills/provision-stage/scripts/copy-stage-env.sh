#!/usr/bin/env bash
# Carries settings from the old stage droplet to its replacement.
#   copy-stage-env.sh OLDHOST NEWHOST
# Run after provision.sh and before the first deploy, which would otherwise fill
# the gaps with placeholders and a new SECRET_KEY_BASE. Adds to NEWHOST's
# app.env each variable it lacks, except GIT_SHA, and copies the tunnel token if
# NEWHOST has none. Values go through SSH pipes; only names are printed.
set -euo pipefail

old=${1:?usage: copy-stage-env.sh OLDHOST NEWHOST}
new=${2:?usage: copy-stage-env.sh OLDHOST NEWHOST}
[ "$old" != "$new" ] || { echo "OLDHOST and NEWHOST are the same" >&2; exit 1; }
ssh_opts=(-o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new)

ssh "${ssh_opts[@]}" "root@$new" 'test -s /etc/mc-emcomm/app.env' ||
  { echo "no app.env on $new; run provision.sh first" >&2; exit 1; }

# shellcheck disable=SC2016
ssh "${ssh_opts[@]}" "root@$old" 'cat /etc/mc-emcomm/app.env' |
  ssh "${ssh_opts[@]}" "root@$new" '
    set -eu
    umask 077
    file=/etc/mc-emcomm/app.env
    while IFS= read -r line; do
      name=${line%%=*}
      case $name in
        "$line" | "" | *[!A-Za-z0-9_]* | GIT_SHA) continue ;;
      esac
      if grep -q "^$name=" "$file"; then
        echo "kept    $name"
      else
        printf "%s\n" "$line" >> "$file"
        echo "copied  $name"
      fi
    done'

if ssh "${ssh_opts[@]}" "root@$new" 'test -s /etc/cloudflared/stage.env'; then
  echo "kept    the tunnel token"
else
  ssh "${ssh_opts[@]}" "root@$old" 'cat /etc/cloudflared/stage.env' |
    ssh "${ssh_opts[@]}" "root@$new" \
      'umask 077; install -d -m 0700 /etc/cloudflared; cat > /etc/cloudflared/stage.env; test -s /etc/cloudflared/stage.env'
  echo "copied  the tunnel token"
fi
