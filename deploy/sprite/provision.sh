#!/usr/bin/env bash
# Provisions the stage Sprite: creates it if needed, then (as root, over
# `sprite exec`) installs Erlang/Elixir, PostgreSQL 17 + PostGIS, and enables
# the PostgreSQL service under systemd. Idempotent: safe to re-run.
#
#   deploy/sprite/provision.sh [SPRITE_NAME]
#
# Default name: mc-emcomm-stage. Requires the `sprite` CLI, logged in.
set -euo pipefail

SPRITE="${1:-${SPRITE_NAME:-mc-emcomm-stage}}"
# Pins: keep in step with mise.toml (see the note in deploy/sprite/README.md).
ERLANG_VERSION="${ERLANG_VERSION:-29.2}"
ELIXIR_VERSION="${ELIXIR_VERSION:-1.20.5-otp-29}"
POSTGRES_MAJOR=17

log() { printf '==> %s\n' "$*"; }

if sprite list 2>/dev/null | grep -qx "$SPRITE"; then
  log "sprite $SPRITE exists"
else
  log "creating sprite $SPRITE"
  sprite create --skip-console "$SPRITE"
fi

log "provisioning $SPRITE as root"
sprite exec -s "$SPRITE" --stdin -- sudo env \
  ERLANG_VERSION="$ERLANG_VERSION" \
  ELIXIR_VERSION="$ELIXIR_VERSION" \
  POSTGRES_MAJOR="$POSTGRES_MAJOR" \
  bash -s <<'REMOTE'
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
log() { printf '  -- %s\n' "$*"; }

## PostgreSQL 17 + PostGIS from the PGDG apt repository (matches CI/dev).
log "apt packages and PGDG repository"
apt-get update -qq
apt-get install -y -qq postgresql-common ca-certificates curl >/dev/null
if [ ! -f /etc/apt/sources.list.d/pgdg.sources ] && [ ! -f /etc/apt/sources.list.d/pgdg.list ]; then
  /usr/share/postgresql-common/pgdg/apt.postgresql.org.sh -y >/dev/null
  apt-get update -qq
fi
if ! dpkg -s "postgresql-$POSTGRES_MAJOR" "postgresql-$POSTGRES_MAJOR-postgis-3" >/dev/null 2>&1; then
  log "installing postgresql-$POSTGRES_MAJOR and PostGIS"
  apt-get install -y -qq "postgresql-$POSTGRES_MAJOR" "postgresql-$POSTGRES_MAJOR-postgis-3" >/dev/null
fi

## Password for the postgres role, kept root-only on the sprite.
secret=/etc/mc-emcomm/postgres-password
install -d -m 0700 /etc/mc-emcomm
if [ ! -s "$secret" ]; then
  (umask 077 && openssl rand -hex 24 > "$secret")
fi
log "postgres role password"
pw=$(cat "$secret")
runuser -u postgres -- psql -v ON_ERROR_STOP=1 -qc "ALTER USER postgres PASSWORD '$pw'"

## Accept password logins from localhost (the app connects over TCP).
hba="/etc/postgresql/$POSTGRES_MAJOR/main/pg_hba.conf"
grep -q '^host all all 127.0.0.1/32 scram-sha-256' "$hba" ||
  echo 'host all all 127.0.0.1/32 scram-sha-256' >> "$hba"

## The packaged postgresql.service is the systemd unit; it starts the cluster
## under root's systemd (the server itself drops to the postgres user, which
## PostgreSQL requires).
log "enabling postgresql under systemd"
systemctl enable postgresql >/dev/null
systemctl restart postgresql

## Erlang / Elixir pinned in mise.toml, installed as mise system installs.
log "Erlang $ERLANG_VERSION, Elixir $ELIXIR_VERSION via mise"
export MISE_DATA_DIR=/usr/local/share/mise
export MISE_SYSTEM_CONFIG_DIR=/etc/mise
mise install "erlang@$ERLANG_VERSION" "elixir@$ELIXIR_VERSION"
# Point the image's global config at the pinned versions; keep its other tools.
sed -i -e "s/^erlang = .*/erlang = \"$ERLANG_VERSION\"/" \
       -e "s/^elixir = .*/elixir = \"$ELIXIR_VERSION\"/" /etc/mise/config.toml
# Runtimes are installed by root; the sprite user runs them too.
chmod -R a+rX "$MISE_DATA_DIR/installs"
mise reshim >/dev/null 2>&1 || true

log "versions"
export PATH="$MISE_DATA_DIR/installs/erlang/$ERLANG_VERSION/bin:$PATH"
"$MISE_DATA_DIR/installs/elixir/$ELIXIR_VERSION/bin/elixir" -v | tail -1
"$MISE_DATA_DIR/installs/erlang/$ERLANG_VERSION/bin/erl" -noshell \
  -eval 'io:format("OTP ~s~n", [erlang:system_info(otp_release)]), halt().'
systemctl is-enabled postgresql
REMOTE

log "done: $SPRITE"
