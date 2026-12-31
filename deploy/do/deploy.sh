#!/usr/bin/env bash
# Build the mc-emcomm release from /opt/mc-emcomm as root, migrate, restart the app.
# Run on the droplet as root (the git hook calls it). Idempotent.
# /etc/mc-emcomm/app.env is written by deploy/do/provision.sh (database, Spaces);
# this script only fills in missing defaults and never overwrites existing keys,
# except GIT_SHA after a successful build and migration.
set -euo pipefail

APP_DIR=/opt/mc-emcomm
ENV_FILE=/etc/mc-emcomm/app.env
# Pinned Erlang/Elixir installed by deploy/do/bootstrap.sh (same versions as mise.toml).
ERLANG_VERSION="${ERLANG_VERSION:-29.2.1}"
ELIXIR_VERSION="${ELIXIR_VERSION:-1.20.5-otp-29}"
export PATH="/usr/local/elixir/$ELIXIR_VERSION/bin:/usr/local/erlang/$ERLANG_VERSION/bin:$PATH"

# A git hook exports GIT_DIR; mix deps.get must not see it.
unset GIT_DIR GIT_WORK_TREE

[ "$(id -u)" -eq 0 ] || { echo "deploy.sh must run as root" >&2; exit 1; }

# Captured before app.env is sourced below, which would replace it with the
# previously recorded value.
deployed_sha="${GIT_SHA:-}"

install -d -m 0700 /etc/mc-emcomm
(umask 077 && touch "$ENV_FILE")

# ensure_var NAME VALUE: append NAME=VALUE unless NAME is already set.
ensure_var() {
  grep -q "^$1=" "$ENV_FILE" || printf '%s=%s\n' "$1" "$2" >> "$ENV_FILE"
}

ensure_var MIX_ENV prod
ensure_var PHX_SERVER true
ensure_var PHX_HOST stage.monroecountyemcomm.org
ensure_var PORT 4000
ensure_var SECRET_KEY_BASE "$(openssl rand -base64 64 | tr -d '\n')"
ensure_var MC_EMCOMM_QR_BASE_URL https://stage.monroecountyemcomm.org
# Placeholders; replace with real values (DEPLOY.md § Resend).
ensure_var RESEND_API_KEY re_placeholder
ensure_var RESEND_WEBHOOK_SECRET whsec_placeholder
ensure_var MAIL_FROM noreply@example.invalid
chmod 0600 "$ENV_FILE"

# The Erlang cookie. Erlang reads it from here (see cookie_from_home in mix.exs)
# and refuses a file that others can read. To rotate it, delete the file and
# deploy, or replace it and restart the app.
COOKIE_FILE=/root/.erlang.cookie
if [ ! -s "$COOKIE_FILE" ]; then
  (umask 077 && openssl rand -hex 32 | tr -d '\n' > "$COOKIE_FILE")
fi
chmod 0400 "$COOKIE_FILE"

set -a
# shellcheck source=/dev/null
. "$ENV_FILE"
set +a

for var in DATABASE_URL BUCKET_NAME AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_ENDPOINT_URL_S3; do
  [ -n "${!var:-}" ] || { echo "$var is missing from $ENV_FILE; run deploy/do/provision.sh" >&2; exit 1; }
done

cd "$APP_DIR"
mix local.hex --force --if-missing
mix local.rebar --force --if-missing
mix deps.get --only prod
mix compile   # generates phoenix-colocated CSS/JS that tailwind needs
mix assets.deploy
mix release --overwrite

_build/prod/rel/mc_emcomm/bin/migrate

# Record the deployed commit for /healthz/version, only once the build and
# migration succeeded. The post-receive hook passes GIT_SHA; a manual run
# without it keeps the recorded value.
if [ -n "$deployed_sha" ]; then
  if grep -q '^GIT_SHA=' "$ENV_FILE"; then
    sed -i "s/^GIT_SHA=.*/GIT_SHA=$deployed_sha/" "$ENV_FILE"
  else
    echo "GIT_SHA=$deployed_sha" >> "$ENV_FILE"
  fi
fi

install -m 0644 /opt/mc-emcomm/deploy/do/app.service /etc/systemd/system/app.service
if [ -f /etc/cloudflared/stage.env ]; then
  install -m 0644 /opt/mc-emcomm/deploy/do/cloudflared-stage.service /etc/systemd/system/cloudflared-stage.service
fi
systemctl daemon-reload
systemctl enable app.service
systemctl restart app.service
if [ -f /etc/cloudflared/stage.env ]; then
  systemctl enable cloudflared-stage.service
  systemctl restart cloudflared-stage.service
fi
