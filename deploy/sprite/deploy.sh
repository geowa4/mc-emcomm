#!/usr/bin/env bash
# Build the mc-emcomm release from /opt/mc-emcomm as root, migrate, restart the app.
# Run on the Sprite as root (the git hook calls it through sudo). Idempotent.
set -euo pipefail

APP_DIR=/opt/mc-emcomm
ENV_FILE=/etc/mc-emcomm/app.env
# Pinned Erlang/Elixir from the image's mise system installs (same versions as mise.toml).
# Absolute paths: mise shims would resolve /opt/mc-emcomm/mise.toml and try to install.
export PATH="/usr/local/share/mise/installs/elixir/1.20.5-otp-29/bin:/usr/local/share/mise/installs/erlang/29.2/bin:$PATH"

[ "$(id -u)" -eq 0 ] || { echo "deploy.sh must run as root" >&2; exit 1; }

# First run: create the env file with a fresh SECRET_KEY_BASE and defaults.
# Replace the RESEND/MAIL/BUCKET placeholders with real values (see DEPLOY.md).
if [ ! -f "$ENV_FILE" ]; then
  install -d -m 0700 /etc/mc-emcomm
  secret=$(openssl rand -base64 64 | tr -d '\n')
  dbpw=$(cat /etc/mc-emcomm/postgres-password)
  umask 077
  cat > "$ENV_FILE" <<ENV
MIX_ENV=prod
PHX_SERVER=true
PHX_HOST=stage.monroecountyemcomm.org
PORT=4000
DATABASE_URL=ecto://postgres:$dbpw@localhost/mc_emcomm_prod
SECRET_KEY_BASE=$secret
MC_EMCOMM_QR_BASE_URL=https://stage.monroecountyemcomm.org
RESEND_API_KEY=re_placeholder
RESEND_WEBHOOK_SECRET=whsec_placeholder
MAIL_FROM=noreply@example.invalid
BUCKET_NAME=placeholder
ENV
  chmod 0600 "$ENV_FILE"
fi
# Record the deployed commit in the env file so /healthz/version reports it.
# The post-receive hook passes GIT_SHA; a manual run reports "unknown".
GIT_SHA=${GIT_SHA:-unknown}
if grep -q '^GIT_SHA=' "$ENV_FILE"; then
  sed -i "s/^GIT_SHA=.*/GIT_SHA=$GIT_SHA/" "$ENV_FILE"
else
  echo "GIT_SHA=$GIT_SHA" >> "$ENV_FILE"
fi

set -a; . "$ENV_FILE"; set +a

# Create the production database once (provision.sh only installs the server).
if ! runuser -u postgres -- psql -tAc "SELECT 1 FROM pg_database WHERE datname = 'mc_emcomm_prod'" | grep -q 1; then
  runuser -u postgres -- createdb mc_emcomm_prod
fi

cd "$APP_DIR"
mix local.hex --force --if-missing
mix local.rebar --force --if-missing
mix deps.get --only prod
mix compile   # generates phoenix-colocated CSS/JS that tailwind needs
mix assets.deploy
mix release --overwrite

_build/prod/rel/mc_emcomm/bin/migrate
install -m 0644 /opt/mc-emcomm/deploy/sprite/app.service /etc/systemd/system/app.service
systemctl daemon-reload
systemctl enable app.service
systemctl restart app.service
