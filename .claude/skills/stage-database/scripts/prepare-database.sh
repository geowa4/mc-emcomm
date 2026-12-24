#!/usr/bin/env bash
# Enables the extensions in a new, empty stage database and makes the app user
# its owner, as doadmin and from the droplet (what provision.sh does at first).
#   prepare-database.sh CLUSTER [--check]
# --check only proves the admin connection works. The admin password goes from
# doctl to psql's environment over SSH stdin and is never shown or stored.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/common.sh"

id=$(cluster_id "${1:?usage: prepare-database.sh CLUSTER [--check]}")
case "${2:-}" in
  "") sql="SET client_min_messages = warning;
CREATE EXTENSION IF NOT EXISTS citext;
CREATE EXTENSION IF NOT EXISTS postgis;
GRANT $DB_USER TO doadmin;
ALTER DATABASE $DB_NAME OWNER TO $DB_USER;" ;;
  --check) sql="SET default_transaction_read_only = on;" ;;
  *) die "usage: prepare-database.sh CLUSTER [--check]" ;;
esac
sql="$sql
SELECT current_user, current_database(), pg_get_userbyid(datdba) AS owner,
  (SELECT string_agg(extname, ', ' ORDER BY extname) FROM pg_extension) AS extensions
FROM pg_database WHERE datname = current_database();"

{
  doctl databases connection "$id" --private --show -o json |
    jq -r '.host, .port, .user, .password'
  printf '%s\n' "$sql"
} | on_stage "set -euo pipefail
IFS= read -r PGHOST; IFS= read -r PGPORT; IFS= read -r PGUSER; IFS= read -r PGPASSWORD
export PGHOST PGPORT PGUSER PGPASSWORD PGDATABASE=$DB_NAME
export PGSSLMODE=verify-full PGSSLROOTCERT=/etc/mc-emcomm/ca-certificate.crt
exec psql -X -q -v ON_ERROR_STOP=1"
