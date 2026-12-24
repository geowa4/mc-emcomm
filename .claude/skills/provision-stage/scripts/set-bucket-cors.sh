#!/usr/bin/env bash
# Replaces the Space's CORS configuration so that browsers on ORIGIN can upload.
#   set-bucket-cors.sh [BUCKET] [ORIGIN]
# The app's own key cannot change CORS, so this creates a full-access key and
# deletes it on every way out, including a failed step. No secret is printed.
# Requires: doctl (authenticated), jq, aws, curl.
set -euo pipefail

bucket=${1:-mc-emcomm-stage}
origin=${2:-https://stage.monroecountyemcomm.org}
region=${DO_REGION:-nyc3}
endpoint="https://$region.digitaloceanspaces.com"
key_name="cors-tmp-$(date +%s)-$$"

[[ $origin =~ ^https://[^/]+$ ]] || { echo "ORIGIN must be https://HOST, without a path" >&2; exit 1; }
for tool in doctl jq aws curl; do
  command -v "$tool" >/dev/null || { echo "$tool is required" >&2; exit 1; }
done

# Finds the key by name, so it is deleted even if reading the create output failed.
# shellcheck disable=SC2329
cleanup() {
  local status=$? keys ids id
  trap - EXIT
  if ! keys=$(doctl spaces keys list --format Name,AccessKey --no-header); then
    echo "WARNING: could not list keys; delete the full-access key $key_name by hand" >&2
    exit 1
  fi
  ids=$(awk -v n="$key_name" '$1 == n { print $2 }' <<<"$keys")
  for id in $ids; do
    if doctl spaces keys delete "$id" <<<y >/dev/null; then
      echo "deleted temporary key $key_name"
    else
      echo "WARNING: delete the full-access key $key_name ($id) by hand" >&2
      status=1
    fi
  done
  exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP

key=$(doctl spaces keys create "$key_name" --grants 'bucket=;permission=fullaccess' -o json --show)
AWS_ACCESS_KEY_ID=$(jq -er '[.. | objects | select(has("access_key"))][0].access_key' <<<"$key")
AWS_SECRET_ACCESS_KEY=$(jq -er '[.. | objects | select(has("access_key"))][0] | (.secret_key // .secret)' <<<"$key")
export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
unset key AWS_SESSION_TOKEN AWS_PROFILE

cors=$(jq -nc --arg origin "$origin" \
  '{CORSRules: [{AllowedOrigins: [$origin], AllowedMethods: ["POST", "GET", "HEAD"], AllowedHeaders: ["*"], ExposeHeaders: ["ETag"], MaxAgeSeconds: 3000}]}')

# A new key can take a few seconds to be accepted.
for attempt in 1 2 3 4 5; do
  aws s3api put-bucket-cors --bucket "$bucket" --cors-configuration "$cors" \
    --endpoint-url "$endpoint" --region "$region" && break
  [ "$attempt" -lt 5 ] || { echo "could not set CORS on $bucket" >&2; exit 1; }
  sleep 3
done
echo "CORS on $bucket now allows $origin only"

curl -si -m 15 -X OPTIONS "https://$bucket.$region.digitaloceanspaces.com/" \
  -H "Origin: $origin" -H 'Access-Control-Request-Method: POST' |
  grep -iE '^HTTP|^access-control-allow'
