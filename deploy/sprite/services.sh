#!/usr/bin/env bash
# Register the Phoenix app as a Sprite service so it gets a per-service URL:
#   https://app--<sprite>--default--<org>.sprites.app
# Run ON the Sprite as root. The service process starts the systemd unit and
# then follows its journal, so the Sprite restarts it if it exits.
# Docs: https://docs.fly.io/sprites/concepts/services
set -euo pipefail

SPRITE_ENV=/.sprite/bin/sprite-env

"$SPRITE_ENV" services delete app >/dev/null 2>&1 || true
"$SPRITE_ENV" services create app \
  --cmd /bin/sh \
  --args "-c,systemctl start app.service && exec journalctl -fu app.service -n 0 --no-pager" \
  --http-port 4000

"$SPRITE_ENV" services get app
