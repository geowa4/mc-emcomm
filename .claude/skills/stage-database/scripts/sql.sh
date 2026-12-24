#!/usr/bin/env bash
# Runs SQL from stdin on the stage database, from the droplet, as the app user.
#   sql.sh [--write] < query.sql
# Read-only unless --write, which runs everything in one transaction.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/common.sh"

case "${1:-}" in
  "") args="" options="-c default_transaction_read_only=on -c statement_timeout=30s" ;;
  --write) args="--single-transaction" options="-c statement_timeout=60s" ;;
  *) die "usage: sql.sh [--write] < query.sql" ;;
esac

on_stage "set -euo pipefail
$PG_ENV
. /etc/mc-emcomm/app.env
pg_env
export PGOPTIONS='$options'
exec psql -X -v ON_ERROR_STOP=1 $args"
