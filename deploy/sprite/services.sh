#!/usr/bin/env bash
# Register the Phoenix app as a Sprite service so it gets a per-service URL:
#   https://app--<sprite>--default--<org>.sprites.app
# Run ON the Sprite (as root). The service process starts the systemd unit and
# then follows its journal, so the Sprite restarts it if it exits.
set -euo pipefail

sprite-env service register app \
  --port 4000 --protocol http --restart always \
  --description "mc-emcomm Phoenix app (systemd unit app.service)" \
  -- /bin/sh -c 'systemctl start app.service && exec journalctl -fu app.service -n 0 --no-pager'

sprite-env service status app
