---
type: operations guide
title: Observability and Health
description: How McEmcomm exposes liveness/readiness/version endpoints, the cached database Health.Probe, Prometheus metrics via PromEx on a private listener, Telemetry metrics, OpenTelemetry tracing, JSON logs, the MCP telemetry plugin, and the dev/admin diagnostic tools.
tags: [observability, health, prometheus, promex, telemetry, opentelemetry, logging, mcp, operations]
verified:
  - by: openwiki/0.11.0
    at: 2026-12-28T18:47:51.315Z
sources:
  - id: openwiki-source-e861243df8e6d1148ae35cb0
    resource: repo://.claude/skills/deploy-stage/SKILL.md
  - id: openwiki-source-0bab16f7cc3ad7df249549d6
    resource: repo://config/config.exs
  - id: openwiki-source-c13bf2ea2bdf4091e10f3e07
    resource: repo://config/prod.exs
  - id: openwiki-source-623d21656e31ebf3d3869697
    resource: repo://config/runtime.exs
  - id: openwiki-source-1a6effb048d19cdd34576d31
    resource: repo://DEPLOY.md
  - id: openwiki-source-9a6c9172ffd422ba23b4cb0b
    resource: repo://deploy/do/app.service
  - id: openwiki-source-19a2c4985d1527fe2ed36c0f
    resource: repo://lib/mc_emcomm_web/controllers/health_controller.ex
  - id: openwiki-source-38ca375f9331df4d8322eba6
    resource: repo://lib/mc_emcomm_web/controllers/oauth_controller.ex
  - id: openwiki-source-35e7648cdfb7262dbe3eb892
    resource: repo://lib/mc_emcomm_web/endpoint.ex
  - id: openwiki-source-771dd8f0eb19700d2d8e532d
    resource: repo://lib/mc_emcomm_web/live/oauth_live/consent.ex
  - id: openwiki-source-d5832dded96571e1255f5dbd
    resource: repo://lib/mc_emcomm_web/mcp/transport.ex
  - id: openwiki-source-b29ac08c20f8fb4276a27713
    resource: repo://lib/mc_emcomm_web/metrics_endpoint.ex
  - id: openwiki-source-f3d4fa9331c605b80166ae1c
    resource: repo://lib/mc_emcomm_web/plugs/trace_context.ex
  - id: openwiki-source-c440261b7012131fce595b92
    resource: repo://lib/mc_emcomm_web/router.ex
  - id: openwiki-source-be4f8e74740cd19d10a546b8
    resource: repo://lib/mc_emcomm_web/telemetry.ex
  - id: openwiki-source-8db048b7a0a03f19039a1932
    resource: repo://lib/mc_emcomm/application.ex
  - id: openwiki-source-104f0ba21569cec324200bc0
    resource: repo://lib/mc_emcomm/health/probe.ex
  - id: openwiki-source-f0afe76aa9dbdb89f1e3f95f
    resource: repo://lib/mc_emcomm/mcp/tools/registry.ex
  - id: openwiki-source-8ac7457cac2fcc08370b6696
    resource: repo://lib/mc_emcomm/prom_ex.ex
  - id: openwiki-source-aa92ae410e8bc103d61ca785
    resource: repo://lib/mc_emcomm/prom_ex/mcp_plugin.ex
  - id: openwiki-source-19fbc20699a8fb92055ed928
    resource: repo://mix.exs
generated: { by: "openwiki/0.11.0", at: "2026-12-28T18:47:51.315Z" }
---

# Observability and Health

McEmcomm's observability has five layers: health endpoints for the platform, a Prometheus scrape surface on a private port, `:telemetry` metric definitions for LiveDashboard, OpenTelemetry traces, and structured JSON logs correlated to those traces. Deployment values (the DigitalOcean stage droplet, env vars) are covered in [Deployment and Configuration](deployment-and-configuration.md); the overall process tree is in [System Overview](../architecture/system-overview.md); the MCP connector that emits most custom events is in [MCP Connector](../integrations/mcp-connector.md).

## Health endpoints

Routes live in an unauthenticated `/healthz` scope in `lib/mc_emcomm_web/router.ex` (no session, no CSRF), handled by `McEmcommWeb.HealthController`:

| Path | Behavior |
| --- | --- |
| `GET /healthz/live` | Always `200 ok`; no dependencies. |
| `GET /healthz/ready` | `200 ready` if the cached probe is true, else `503 not ready`. |
| `GET /healthz/version` | JSON `{"version": <git sha>}` from `Application.fetch_env!(:mc_emcomm, :git_sha)`. |

All three responses carry `cache-control: no-store`, so a CDN or proxy cannot replay a stale 200 and mask an unready instance. The git SHA comes from the `GIT_SHA` env var (read at runtime; on stage `deploy/do/deploy.sh` records it in `/etc/mc-emcomm/app.env` after a successful build and migration; defaults to `"unknown"`) in `config/runtime.exs`, and is also used as the OpenTelemetry `service.version`.

In production, `force_ssl` in `config/prod.exs` excludes `/healthz/live` and `/healthz/ready` so health checks made over plain HTTP on the host itself are not redirected to HTTPS; the hosts `localhost` and `127.0.0.1` are excluded too. `/healthz/version` is not excluded.

### Health.Probe

`McEmcomm.Health.Probe` is a GenServer that keeps readiness off the request path:

- On `init` it writes `false` into `:persistent_term` and immediately probes via `handle_continue`, then re-probes every 10 seconds with `Process.send_after`.
- `check/0` runs `SELECT 1` through `Ecto.Adapters.SQL.query(McEmcomm.Repo, ...)`; any non-OK result, raised exception, or `:exit` (e.g. pool down) counts as `false`.
- `ready?/0` reads the persistent term, defaulting to `false`, so `/healthz/ready` never touches the connection pool and the instance is "not ready" until the first successful probe.
- Consequence: readiness can lag a real database failure or recovery by up to one interval (10s).

`McEmcomm.Application` starts the probe only when `:start_health_probe` is truthy (default true; disabled in `config/test.exs`, because the boot-time query would collide with the SQL sandbox being switched to manual mode). Tests that need it start their own (see `test/mc_emcomm/health/probe_test.exs`, `probe_failure_test.exs`, and `test/mc_emcomm_web/controllers/health_controller_test.exs`, which also asserts the no-store header on all three paths).

### Stage wiring

Since the Fly.io deployment was removed, no platform polls these endpoints or gates routing on them. On the DigitalOcean stage droplet, systemd keeps the release up (`app.service` has `Restart=always` and is enabled at boot), the Cloudflare Tunnel routes every request to `localhost:4000` regardless of readiness, and a deploy is checked by hand, as the `deploy-stage` skill describes: `curl -s https://stage.monroecountyemcomm.org/healthz/version` should return the pushed SHA (which `deploy.sh` writes into `GIT_SHA`) and `/healthz/ready` should return `ready`. The version check matters because the deploying `git push` exits 0 even when the deploy failed (see [Deployment and Configuration](deployment-and-configuration.md)). The app must still run continuously, because the probe and PromEx are in-process.

## Prometheus metrics (PromEx + private listener)

`McEmcomm.PromEx` declares the plugins: `PromEx.Plugins.Application`, `Beam`, `Phoenix` (bound to `McEmcommWeb.Router` and `McEmcommWeb.Endpoint`), `Ecto`, and the custom `McEmcomm.PromEx.MCPPlugin`. The module does not override `dashboards/0`, so PromEx's default of no bundled Grafana dashboards applies.

PromEx's own Cowboy metrics server and Grafana integration are disabled in `config/config.exs` (`metrics_server: :disabled`, `grafana: :disabled`). Instead, `McEmcomm.Application` starts a dedicated Bandit listener as the last supervision child, after `McEmcommWeb.Endpoint`:

```elixir
{Bandit, plug: McEmcommWeb.MetricsEndpoint, port: Application.fetch_env!(:mc_emcomm, :metrics_port)}
```

`McEmcommWeb.MetricsEndpoint` is a minimal `Plug.Builder` pipeline: `PromEx.Plug` serves `GET /metrics` (Prometheus text), and everything else gets a 404. The port defaults to 9091 (`METRICS_PORT` in prod runtime config). The listener binds every interface and stays private on stage because the cloud firewall admits inbound SSH only, so never open that port there. The stage tunnel routes only port 4000, and no scraper is configured in the repository, so collecting these metrics means pointing a Prometheus at the private port yourself. `test/mc_emcomm_web/metrics_endpoint_test.exs` checks the text/plain 200 and the 404 fallthrough.

`McEmcomm.PromEx` is the first child in the supervision tree, ahead of `McEmcommWeb.Telemetry` and the Repo.

## Telemetry (`McEmcommWeb.Telemetry`)

This supervisor runs a `telemetry_poller` (10s period, with no custom periodic measurements defined) and exposes `metrics/0`, a `Telemetry.Metrics` list covering Phoenix endpoint/router/socket/channel timings, `mc_emcomm.repo.query.*` timings, the MCP request/tool/OAuth metrics, and VM memory and run-queue lengths. No reporter is attached as a child; the list is consumed by LiveDashboard (`metrics: McEmcommWeb.Telemetry`). Prometheus output comes from PromEx, not from this list. To add a new dashboard metric, define it here; to add a periodic measurement, add it to `periodic_measurements/0` and make it call `:telemetry.execute/3`.

## MCP telemetry plugin

The MCP connector emits three telemetry events:

- `[:mc_emcomm, :mcp, :request, :stop]` from `McEmcommWeb.MCP.Transport`, with `duration` (monotonic native time since `mcp_started_at`), metadata `method`, `tool`, `outcome` (e.g. `:ok`, `:tool_error`, `:error`, `:insufficient_scope`), and `user_id`. It deliberately carries nothing that could identify a token.
- `[:mc_emcomm, :mcp, :tool, :stop]` from a `:telemetry.span/3` in `McEmcomm.MCP.Tools.Registry` around each tool execution, with `tool`, `user_id`, and `outcome` (`:ok` or `:error`) metadata.
- `[:mc_emcomm, :mcp, :oauth]` with `%{count: 1}` and `operation`/`outcome` metadata, emitted by `OAuthController` and the consent LiveView.

`McEmcomm.PromEx.MCPPlugin` (a `PromEx.Plugin`) turns them into Prometheus metrics:

| Metric | Source event | Tags |
| --- | --- | --- |
| `mc_emcomm_mcp_requests_total` (counter) | request stop | `method`, `outcome` |
| `mc_emcomm_mcp_request_duration_milliseconds` (histogram) | request stop | `method` |
| `mc_emcomm_mcp_tool_calls_total` (counter) | tool stop | `tool`, `outcome` |
| `mc_emcomm_mcp_tool_duration_milliseconds` (histogram) | tool stop | `tool` |
| `mc_emcomm_mcp_oauth_operations_total` (counter) | oauth | `operation`, `outcome` |

Histogram buckets are 10, 50, 100, 250, 500, 1000, 2500, 5000 ms. `user_id` is intentionally not a Prometheus tag (cardinality). When adding MCP events, emit them in the transport/controllers and add a matching metric in this plugin (Prometheus) and/or in `McEmcommWeb.Telemetry` (LiveDashboard).

## OpenTelemetry

- **Setup:** `McEmcomm.Application.start/2` calls `setup_opentelemetry/0` before the supervision tree starts, so the first request is traced: `OpentelemetryPhoenix.setup(adapter: :bandit, liveview: true)`, `OpentelemetryBandit.setup()`, and `OpentelemetryEcto.setup([:mc_emcomm, :repo])`.
- **Exporter selection:** `config/config.exs` sets `traces_exporter: :none`. In prod, `config/runtime.exs` switches to `:otlp` only when `OTEL_EXPORTER_OTLP_ENDPOINT` is set (the exporter reads `_ENDPOINT`/`_HEADERS`/`_PROTOCOL` itself), so a deployment without a collector stays quiet.
- **Resource:** `service.name = "mc_emcomm"`, `service.version = GIT_SHA`.
- **Releases:** in `mix.exs`, `opentelemetry_exporter` is `:permanent` and `opentelemetry` is `:temporary`. The exporter is listed first so that it starts before the SDK and outlives it on shutdown; keep that order.
- **MCP spans:** `MCP.Transport.trace/4` extracts `traceparent`/`tracestate`/`baggage` from the request's `_meta`, parenting an `mcp.<method>` span on it (falling back to the Bandit request span). Attributes include `mcp.method.name`, `mcp.protocol.version`, `mcp.client.name`/`version`, `enduser.id`, and `mcp.tool.name` for tool calls.

## JSON logs and trace correlation

`McEmcommWeb.Plugs.TraceContext` runs in the endpoint right after `Plug.RequestId` and `Plug.Telemetry`. If an OpenTelemetry span context is current (started by `opentelemetry_bandit`), it sets `Logger.metadata` `trace_id` and `span_id` to the hex ids; if the context is `:undefined` it leaves the conn untouched. See `test/mc_emcomm_web/plugs/trace_context_test.exs`.

Log formatting:

- Base config (dev/test) uses the text format `$time $metadata[$level] $message` with metadata `request_id`, `trace_id`, `span_id`.
- In prod, `config/runtime.exs` installs `LoggerJSON.Formatters.Basic` on the default handler with the same three metadata keys. `config/prod.exs` sets level `:info`.

So a prod log line can be joined to its trace through `trace_id`, and to the request through `request_id`.

## Developer and admin diagnostics

- **LiveDashboard** is mounted at `/dev/dashboard` in every environment, but only behind `:browser`, `:require_authenticated_user`, and `:require_admin_user`. Being logged in is not enough because registration is open and the dashboard exposes process state, ETS contents, and application environment (API keys, DB URL). It uses `McEmcommWeb.Telemetry.metrics/0`, the Repo for Ecto stats, and the CSP nonce assigns. `Phoenix.LiveDashboard.RequestLogger` is also plugged into the endpoint.
- **Tidewave dev MCP:** the endpoint plugs `Tidewave` only when `Mix.env() == :dev`. It serves a dev-only MCP server at `/tidewave/mcp` for coding agents, accepts local connections only, and the dependency is `only: :dev` in `mix.exs`. It is unrelated to the product's own MCP connector at `/mcp`.

## Operational checklist

- Instance stuck "not ready": check database connectivity; the probe retries every 10s and fails closed.
- No traces: confirm `OTEL_EXPORTER_OTLP_ENDPOINT` is set in prod; otherwise the exporter is `:none`.
- No metrics: scrape the private `METRICS_PORT` (default 9091), not the public port.
- Which build is running: `GET /healthz/version`.
