#!/usr/bin/env bash
# Prepares a fresh Ubuntu 24.04 droplet to build and run mc-emcomm. Runs ON the
# droplet as root; deploy/do/provision.sh pipes it over SSH. Idempotent.
#
# Installs: swap (the 1 GB droplet needs it to compile), build tools, the
# PostgreSQL client (psql, for CREATE EXTENSION and runbook work), Erlang and
# Elixir (prebuilt hex.pm builds, pinned like mise.toml), and cloudflared.
# The database is DigitalOcean Managed PostgreSQL; nothing database-side is
# installed locally.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

ERLANG_VERSION="${ERLANG_VERSION:-29.2.1}"
ELIXIR_VERSION="${ELIXIR_VERSION:-1.20.5-otp-29}"
SWAP_SIZE="${SWAP_SIZE:-2G}"

log() { printf '  -- %s\n' "$*"; }

[ "$(id -u)" -eq 0 ] || { echo "bootstrap.sh must run as root" >&2; exit 1; }

if [ -z "$(swapon --show=NAME --noheadings)" ]; then
  log "swap $SWAP_SIZE"
  fallocate -l "$SWAP_SIZE" /swapfile
  chmod 600 /swapfile
  mkswap /swapfile >/dev/null
  swapon /swapfile
  grep -q '^/swapfile ' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi

log "apt packages"
apt-get update -qq
apt-get install -y -qq build-essential git curl unzip ca-certificates gnupg \
  openssl libssl-dev libncurses-dev postgresql-client >/dev/null

if [ ! -x "/usr/local/erlang/$ERLANG_VERSION/bin/erl" ]; then
  log "Erlang/OTP $ERLANG_VERSION"
  erl_root="/usr/local/erlang/$ERLANG_VERSION"
  mkdir -p "$erl_root"
  curl -fsSL "https://builds.hex.pm/builds/otp/ubuntu-24.04/OTP-$ERLANG_VERSION.tar.gz" |
    tar xz --strip-components=1 -C "$erl_root"
  # Install rewrites the paths in the tree it is run from (ERL_ROOT must exist).
  "$erl_root/Install" -minimal "$erl_root" >/dev/null
fi

if [ ! -x "/usr/local/elixir/$ELIXIR_VERSION/bin/elixir" ]; then
  log "Elixir $ELIXIR_VERSION"
  zip=$(mktemp)
  curl -fsSL -o "$zip" "https://builds.hex.pm/builds/elixir/v$ELIXIR_VERSION.zip"
  mkdir -p "/usr/local/elixir/$ELIXIR_VERSION"
  unzip -qo "$zip" -d "/usr/local/elixir/$ELIXIR_VERSION"
  rm -f "$zip"
fi

if ! command -v cloudflared >/dev/null; then
  log "cloudflared"
  install -d -m 0755 /usr/share/keyrings
  curl -fsSL https://pkg.cloudflare.com/cloudflare-main.gpg -o /usr/share/keyrings/cloudflare-main.gpg
  echo 'deb [signed-by=/usr/share/keyrings/cloudflare-main.gpg] https://pkg.cloudflare.com/cloudflared any main' \
    > /etc/apt/sources.list.d/cloudflared.list
  apt-get update -qq
  apt-get install -y -qq cloudflared >/dev/null
fi

log "versions"
PATH="/usr/local/erlang/$ERLANG_VERSION/bin:$PATH" "/usr/local/elixir/$ELIXIR_VERSION/bin/elixir" -v | tail -1
cloudflared --version
psql --version
