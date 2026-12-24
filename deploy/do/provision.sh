#!/usr/bin/env bash
# Provisions the stage environment on DigitalOcean with doctl. Idempotent:
# existing resources (found by name) are reused; the app env file on the
# droplet is written once and never overwritten.
#
#   SSH_KEY=<fingerprint|id> deploy/do/provision.sh [NAME]
#
# Creates, in one region and the region's default VPC:
#   - Droplet NAME            s-1vcpu-1gb, ubuntu-24-04-x64 (25 GB disk)
#   - Managed PostgreSQL 18   NAME-db, db-s-1vcpu-1gb, 10 GiB, 1 node,
#                             trusted sources = the droplet only
#   - database mc_emcomm_stage + user mc_emcomm, extensions citext and postgis
#   - Cloud firewall          inbound SSH only (the tunnel is outbound)
#   - Spaces bucket + key     private bucket, read/write key for the app
# then bootstraps the droplet (deploy/do/bootstrap.sh) and writes
# /etc/mc-emcomm/app.env there. Secrets travel over SSH stdin only; they are
# never printed, never written to a local file.
#
# Requires: doctl (authenticated), jq, aws CLI (to create the Space), ssh.
# Optional environment (all names only; values come from your shell):
#   DO_REGION        default nyc3 (Droplet, database and Space share it)
#   DROPLET_NAME     default NAME when no argument is given
#   BUCKET_NAME      Space name, default NAME
#   DB_CLUSTER       managed database cluster, default NAME-db
#   APP_HOST         public host, the bucket CORS origin; default stage.monroecountyemcomm.org
#   TUNNEL_TOKEN     Cloudflare Tunnel token -> /etc/cloudflared/stage.env
#   RESEND_API_KEY, RESEND_WEBHOOK_SECRET, MAIL_FROM (bare address, no display name)   -> app.env
# After it finishes, run deploy/do/git-push.sh HOST (the deploy-stage skill).
set -euo pipefail

NAME="${1:-${DROPLET_NAME:-mc-emcomm-stage}}"
REGION="${DO_REGION:-nyc3}"
SSH_KEY="${SSH_KEY:?set SSH_KEY to an ssh key fingerprint or id (doctl compute ssh-key list)}"
DB_CLUSTER="${DB_CLUSTER:-$NAME-db}"
DB_NAME=mc_emcomm_stage
DB_USER=mc_emcomm
BUCKET_NAME="${BUCKET_NAME:-$NAME}"
SPACES_ENDPOINT="https://$REGION.digitaloceanspaces.com"
APP_HOST="${APP_HOST:-stage.monroecountyemcomm.org}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SSH_OPTS=(-o StrictHostKeyChecking=accept-new -o ConnectTimeout=10)

log() { printf '==> %s\n' "$*"; }
# listed NAME: true when NAME is a whole line on stdin (avoids grep -q in a pipe).
listed() { local out; out=$(cat); grep -qx -- "$1" <<<"$out"; }

for tool in doctl jq aws ssh; do
  command -v "$tool" >/dev/null || { echo "$tool is required" >&2; exit 1; }
done

## Droplet ------------------------------------------------------------------
droplet_id=$(doctl compute droplet list --format ID,Name --no-header | awk -v n="$NAME" '$2 == n { print $1 }')
if [ -n "$droplet_id" ]; then
  log "droplet $NAME exists ($droplet_id)"
else
  log "creating droplet $NAME"
  droplet_id=$(doctl compute droplet create "$NAME" \
    --region "$REGION" --size s-1vcpu-1gb --image ubuntu-24-04-x64 \
    --ssh-keys "$SSH_KEY" --tag-names mc-emcomm,stage \
    --enable-monitoring --wait --format ID --no-header)
fi
host=$(doctl compute droplet get "$droplet_id" --format PublicIPv4 --no-header)

## Cloud firewall: SSH in, everything out -------------------------------------
if ! doctl compute firewall list --format Name --no-header | listed "$NAME-fw"; then
  log "creating firewall $NAME-fw"
  doctl compute firewall create --name "$NAME-fw" \
    --inbound-rules "protocol:tcp,ports:22,address:0.0.0.0/0,address:::/0" \
    --outbound-rules "protocol:tcp,ports:all,address:0.0.0.0/0,address:::/0 protocol:udp,ports:all,address:0.0.0.0/0,address:::/0 protocol:icmp,address:0.0.0.0/0,address:::/0" \
    --droplet-ids "$droplet_id" >/dev/null
fi

## Managed PostgreSQL ---------------------------------------------------------
db_id=$(doctl databases list --format ID,Name --no-header | awk -v n="$DB_CLUSTER" '$2 == n { print $1 }')
if [ -n "$db_id" ]; then
  log "database cluster $DB_CLUSTER exists ($db_id)"
else
  log "creating database cluster $DB_CLUSTER (several minutes)"
  db_id=$(doctl databases create "$DB_CLUSTER" --engine pg --version 18 \
    --region "$REGION" --size db-s-1vcpu-1gb --num-nodes 1 --storage-size-mib 10240 \
    --wait --format ID --no-header)
fi

log "trusted sources: droplet $droplet_id only"
doctl databases firewalls replace "$db_id" --rule "droplet:$droplet_id" >/dev/null

if ! doctl databases db list "$db_id" --format Name --no-header | listed "$DB_NAME"; then
  log "creating database $DB_NAME"
  doctl databases db create "$db_id" "$DB_NAME" >/dev/null
fi
if ! doctl databases user list "$db_id" --format Name --no-header | listed "$DB_USER"; then
  log "creating database user $DB_USER"
  doctl databases user create "$db_id" "$DB_USER" >/dev/null
fi

## Spaces ---------------------------------------------------------------------
# doctl manages Spaces keys but cannot create buckets, so a short-lived
# full-access key creates the bucket through the S3 API and is then deleted.
# The app gets a separate key scoped to this one bucket.

## Bootstrap the droplet (waits for SSH on a fresh one) -----------------------
log "waiting for SSH on $host"
for _ in $(seq 1 30); do
  ssh "${SSH_OPTS[@]}" "root@$host" true 2>/dev/null && break
  sleep 5
done
log "bootstrapping $NAME"
ssh "${SSH_OPTS[@]}" "root@$host" bash -s < "$HERE/bootstrap.sh"
env_exists=$(ssh "${SSH_OPTS[@]}" "root@$host" 'test -s /etc/mc-emcomm/app.env && echo yes || echo no')

if [ "$env_exists" = yes ]; then
  log "app.env already present on $NAME; leaving it (and its keys) untouched"
else
  log "creating Space $BUCKET_NAME and its app key"
  admin=$(doctl spaces keys create "$NAME-admin" --grants 'bucket=;permission=fullaccess' -o json --show)
  admin_name="$NAME-admin"
  admin_id=$(jq -r '[.. | objects | select(has("access_key"))][0].access_key' <<<"$admin")
  admin_secret=$(jq -r '[.. | objects | select(has("access_key"))][0] | (.secret_key // .secret)' <<<"$admin")
  if ! AWS_ACCESS_KEY_ID="$admin_id" AWS_SECRET_ACCESS_KEY="$admin_secret" \
    aws s3api head-bucket --bucket "$BUCKET_NAME" --endpoint-url "$SPACES_ENDPOINT" --region "$REGION" 2>/dev/null; then
    AWS_ACCESS_KEY_ID="$admin_id" AWS_SECRET_ACCESS_KEY="$admin_secret" \
      aws s3api create-bucket --bucket "$BUCKET_NAME" --acl private \
      --endpoint-url "$SPACES_ENDPOINT" --region "$REGION" >/dev/null
  fi
  # Members upload straight from the browser to the Space (presigned POST), a
  # cross-site request: the bucket must allow the app's origin.
  cors=$(jq -nc --arg origin "https://$APP_HOST" \
    '{CORSRules: [{AllowedOrigins: [$origin], AllowedMethods: ["POST", "GET", "HEAD"], AllowedHeaders: ["*"], ExposeHeaders: ["ETag"], MaxAgeSeconds: 3000}]}')
  AWS_ACCESS_KEY_ID="$admin_id" AWS_SECRET_ACCESS_KEY="$admin_secret" \
    aws s3api put-bucket-cors --bucket "$BUCKET_NAME" --cors-configuration "$cors" \
    --endpoint-url "$SPACES_ENDPOINT" --region "$REGION"
  doctl spaces keys delete "$admin_id" <<<y >/dev/null || echo "delete key $admin_name ($admin_id) by hand" >&2
  unset admin admin_secret

  app_key=$(doctl spaces keys create "$NAME-app" --grants "bucket=$BUCKET_NAME;permission=readwrite" -o json --show)
  app_id=$(jq -r '[.. | objects | select(has("access_key"))][0].access_key' <<<"$app_key")
  app_secret=$(jq -r '[.. | objects | select(has("access_key"))][0] | (.secret_key // .secret)' <<<"$app_key")
  unset app_key

  ## Database extensions and ownership, run on the droplet (the only trusted source).
  # `doctl databases connection` has no --database/--user flags: it returns the
  # doadmin URI for defaultdb, so swap the database name in the path.
  db_admin_uri=$(doctl databases connection "$db_id" --private --show --format URI --no-header)
  db_admin_uri="${db_admin_uri%%\?*}"
  db_admin_uri="${db_admin_uri%/*}/$DB_NAME?sslmode=require"
  ssh "${SSH_OPTS[@]}" "root@$host" 'install -d -m 0700 /etc/mc-emcomm && umask 077 && cat > /etc/mc-emcomm/ca-certificate.crt' \
    < <(doctl databases get-ca "$db_id" --format Certificate --no-header)
  log "enabling citext and postgis; handing $DB_NAME to $DB_USER"
    # The URI (it carries the admin password) is the first stdin line, never an argument.
  printf '%s\n' "$db_admin_uri" \
    "CREATE EXTENSION IF NOT EXISTS citext;" \
    "CREATE EXTENSION IF NOT EXISTS postgis;" \
    "GRANT $DB_USER TO doadmin;" \
    "ALTER DATABASE $DB_NAME OWNER TO $DB_USER;" |
    ssh "${SSH_OPTS[@]}" "root@$host" 'read -r uri; psql "$uri" -v ON_ERROR_STOP=1 -q'

  unset db_admin_uri

  ## Connection URI for the app user over the private network, verified TLS.
  # The user's password is only shown with --show; percent-encode it for the URI.
  db_host=$(doctl databases connection "$db_id" --private -o json | jq -r '.host')
  db_port=$(doctl databases connection "$db_id" --private -o json | jq -r '.port')
  app_pw=$(doctl databases user get "$db_id" "$DB_USER" --show -o json | jq -r '.[0].password')
  # Ecto ignores ?sslmode; runtime.exs reads DATABASE_CA_CERT_FILE instead.
  app_uri="ecto://$DB_USER:$(printf %s "$app_pw" | jq -sRr @uri)@$db_host:$db_port/$DB_NAME"
  unset app_pw

  {
    printf '%s\n' "DATABASE_URL=$app_uri" \
      "DATABASE_CA_CERT_FILE=/etc/mc-emcomm/ca-certificate.crt" \
      "BUCKET_NAME=$BUCKET_NAME" \
      "AWS_ACCESS_KEY_ID=$app_id" \
      "AWS_SECRET_ACCESS_KEY=$app_secret" \
      "AWS_REGION=$REGION" \
      "AWS_ENDPOINT_URL_S3=$SPACES_ENDPOINT"
    [ -z "${RESEND_API_KEY:-}" ] || printf '%s\n' "RESEND_API_KEY=$RESEND_API_KEY"
    [ -z "${RESEND_WEBHOOK_SECRET:-}" ] || printf '%s\n' "RESEND_WEBHOOK_SECRET=$RESEND_WEBHOOK_SECRET"
    [ -z "${MAIL_FROM:-}" ] || printf '%s\n' "MAIL_FROM=$MAIL_FROM"
  } | ssh "${SSH_OPTS[@]}" "root@$host" 'umask 077; install -d -m 0700 /etc/mc-emcomm; cat > /etc/mc-emcomm/app.env'
  unset app_uri app_secret
fi

if [ -n "${TUNNEL_TOKEN:-}" ]; then
  log "writing /etc/cloudflared/stage.env"
  printf 'TUNNEL_TOKEN=%s\n' "$TUNNEL_TOKEN" |
    ssh "${SSH_OPTS[@]}" "root@$host" 'umask 077; install -d -m 0700 /etc/cloudflared; cat > /etc/cloudflared/stage.env'
fi

log "done: $NAME at $host (database $db_id)"
echo "next: deploy/do/git-push.sh $host"
