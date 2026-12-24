#!/usr/bin/env bash
# Runs a second development server beside the one on port 4000.
#   .claude/skills/run-dev-app/scripts/second-server.sh [PORT]     # default 4001
# It shares the first server's database, S3Mock, and compiled code. It differs in:
#   - the metrics listener, fixed at 9091 in config/config.exs, takes any free port
#   - no asset watchers; the first server's keep priv/static/assets current
#   - no APRS-IS client, so an active net does not log beacons twice
set -euo pipefail

port=${1:-4001}
origin="http://localhost:$port"
cd "$(dirname "${BASH_SOURCE[0]}")/../../../.."

if (exec 3<>"/dev/tcp/127.0.0.1/$port") 2>/dev/null; then
  echo "port $port is already in use" >&2
  exit 1
fi

export PORT="$port" MIX_ENV=dev
# config/runtime.exs defaults these to port 4000.
export MC_EMCOMM_QR_BASE_URL="$origin" MC_EMCOMM_OAUTH_ISSUER="$origin"
export MC_EMCOMM_MCP_RESOURCE_URL="$origin/mcp"
# The same S3Mock defaults as `mix dev.server`; exported variables win.
export AWS_ACCESS_KEY_ID="${AWS_ACCESS_KEY_ID:-s3mock}"
export AWS_SECRET_ACCESS_KEY="${AWS_SECRET_ACCESS_KEY:-s3mock}"
export AWS_REGION="${AWS_REGION:-us-east-1}"
export AWS_ENDPOINT_URL_S3="${AWS_ENDPOINT_URL_S3:-http://localhost:9090}"
export BUCKET_NAME="${BUCKET_NAME:-mc-emcomm-dev}"

exec mix run --no-start --no-halt -e '
  endpoint = Application.fetch_env!(:mc_emcomm, McEmcommWeb.Endpoint)
  Application.put_env(:mc_emcomm, McEmcommWeb.Endpoint, Keyword.merge(endpoint, server: true, watchers: []))
  Application.put_env(:mc_emcomm, :metrics_port, 0)
  Application.put_env(:mc_emcomm, :start_aprs_client, false)
  {:ok, _apps} = Application.ensure_all_started(:mc_emcomm)
'
