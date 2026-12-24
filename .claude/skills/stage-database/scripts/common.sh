# shellcheck shell=bash disable=SC2034,SC2016
# Sourced by the scripts beside it. Nothing here prints a credential.
DROPLET="${DROPLET_NAME:-mc-emcomm-stage}"
DB_NAME=mc_emcomm_stage
DB_USER=mc_emcomm

die() { echo "$*" >&2; exit 1; }

stage_host() { doctl compute droplet get "$DROPLET" --format PublicIPv4 --no-header; }

on_stage() { ssh -o BatchMode=yes -o ConnectTimeout=10 "root@$(stage_host)" "$@"; }

# cluster_id NAME|ID: the id of the one cluster with that name or id.
cluster_id() {
  local id
  id=$(doctl databases list --format ID,Name --no-header |
    awk -v c="$1" '$1 == c || $2 == c { print $1 }')
  [ "$(wc -w <<<"$id")" -eq 1 ] || die "no single cluster is called $1"
  echo "$id"
}

private_host() { doctl databases connection "$1" --private -o json | jq -r .host; }

# Runs on the droplet: turns DATABASE_URL from app.env into libpq variables, so
# the password is never an argument.
PG_ENV='
pg_env() {
  local url=${DATABASE_URL#*://} cred rest pw
  cred=${url%@*}; rest=${url##*@}; pw=${cred#*:}
  PGUSER=${cred%%:*}; PGHOST=${rest%%:*}; PGDATABASE=${rest#*/}
  PGPORT=${rest#*:}; PGPORT=${PGPORT%%/*}
  printf -v PGPASSWORD %b "${pw//%/\\x}"
  PGSSLMODE=verify-full; PGSSLROOTCERT=$DATABASE_CA_CERT_FILE
  export PGUSER PGHOST PGPORT PGDATABASE PGPASSWORD PGSSLMODE PGSSLROOTCERT
}
'
