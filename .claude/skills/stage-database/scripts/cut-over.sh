#!/usr/bin/env bash
# Points stage at another cluster, such as a restored one.
#   cut-over.sh CLUSTER            check only: connects from the droplet, read-only
#   cut-over.sh CLUSTER --apply    also rewrites app.env and restarts the app
# --apply keeps the old files beside the new ones as *.before-cutover.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/common.sh"

id=$(cluster_id "${1:?usage: cut-over.sh CLUSTER [--apply]}")
case "${2:-}" in
  "") apply=no ;;
  --apply) apply=yes ;;
  *) die "usage: cut-over.sh CLUSTER [--apply]" ;;
esac

status=$(doctl databases get "$id" --format Status --no-header)
[ "$status" = online ] || die "cluster $1 is $status, not online"
droplet=$(doctl compute droplet get "$DROPLET" --format ID --no-header)
rules=$(doctl databases firewalls list "$id" -o json | jq -r '.[]? | "\(.type):\(.value)"')
[ "$rules" = "droplet:$droplet" ] ||
  die "trusted sources must be the droplet alone: doctl databases firewalls replace $id --rule droplet:$droplet"

# On stdin: the new DATABASE_URL, then the cluster's CA certificate.
{
  doctl databases user get "$id" "$DB_USER" --show -o json | jq -r '.[0].password' |
    jq -rR --arg at "$(doctl databases connection "$id" --private -o json | jq -r '"\(.host):\(.port)"')" \
      --arg user "$DB_USER" --arg db "$DB_NAME" '"ecto://\($user):\(@uri)@\($at)/\($db)"'
  doctl databases get-ca "$id" --format Certificate --no-header
} | on_stage "set -euo pipefail
umask 077
$PG_ENV
apply=$apply
$(cat <<'REMOTE'
dir=/etc/mc-emcomm
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
IFS= read -r DATABASE_URL
cat > "$work/ca"
DATABASE_CA_CERT_FILE=$work/ca
pg_env
PGOPTIONS='-c default_transaction_read_only=on' psql -X -v ON_ERROR_STOP=1 <<'SQL'
SELECT current_setting('server_version') AS version, pg_get_userbyid(datdba) AS owner,
  (SELECT string_agg(extname, ', ' ORDER BY extname) FROM pg_extension) AS extensions,
  (SELECT max(version) FROM schema_migrations) AS last_migration
FROM pg_database WHERE datname = current_database();
SQL
if [ "$apply" = no ]; then echo "check only; nothing was changed"; exit 0; fi

grep -v '^DATABASE_URL=' "$dir/app.env" > "$work/env"
printf 'DATABASE_URL=%s\n' "$DATABASE_URL" >> "$work/env"
cp -p "$dir/app.env" "$dir/app.env.before-cutover"
cp -p "$dir/ca-certificate.crt" "$dir/ca-certificate.crt.before-cutover"
cat "$work/ca" > "$dir/ca-certificate.crt"
cat "$work/env" > "$dir/app.env"
systemctl restart app
for _ in $(seq 1 30); do
  if curl -fs -m 5 http://localhost:4000/healthz/ready; then echo; exit 0; fi
  sleep 2
done
echo "the app is not ready after the cutover" >&2
exit 1
REMOTE
)"
