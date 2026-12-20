import Config

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.
# The block below contains prod specific runtime configuration.

# ## Build identity
#
# GIT_SHA is baked into the release image by the Dockerfile (`--build-arg
# GIT_SHA=...`); a release built without it reports `unknown`. It is served at
# /healthz/version and attached to every trace as service.version.
git_sha = System.get_env("GIT_SHA", "unknown")
config :mc_emcomm, git_sha: git_sha
config :opentelemetry, resource: %{service: %{name: "mc_emcomm", version: git_sha}}

# ## mc_emcomm application config (§16)
#
# QR_BASE_URL is the canonical public origin the sighting QR codes encode
# (no trailing slash). SIGHTING_RAW_RETENTION_DAYS drives the retention task
# (§20). NOMINATIM_USER_AGENT identifies the app per the Nominatim usage
# policy (§13) if geocoding is ever enabled. MAP_TILE_URL is the OSM tile
# endpoint used by Leaflet (§12).
config :mc_emcomm,
  qr_base_url: System.get_env("MC_EMCOMM_QR_BASE_URL", "http://localhost:4000"),
  sighting_raw_retention_days:
    String.to_integer(System.get_env("MC_EMCOMM_SIGHTING_RAW_RETENTION_DAYS", "90")),
  nominatim_user_agent:
    System.get_env("MC_EMCOMM_NOMINATIM_USER_AGENT", "mc_emcomm (dev; contact@example.com)"),
  map_tile_url:
    System.get_env("MC_EMCOMM_MAP_TILE_URL", "https://tile.openstreetmap.org/{z}/{x}/{y}.png"),
  # AWS_ENDPOINT_URL_S3 is read by req_s3 itself; it is mirrored here so the
  # Content-Security-Policy can name the bucket origin the browser talks to
  # directly — presigned <img> URLs, and `external:` uploads posted by XHR.
  storage_url: System.get_env("AWS_ENDPOINT_URL_S3"),
  # APRS-IS (McEmcomm.Aprs.Client): one receive-only connection whose filter is
  # a radius of APRS_RADIUS_KM around every net location. APRS_CALLSIGN is
  # only how the client identifies itself to the server; with the default
  # passcode -1 it never transmits.
  aprs: [
    server: System.get_env("MC_EMCOMM_APRS_SERVER", "rotate.aprs2.net"),
    port: String.to_integer(System.get_env("MC_EMCOMM_APRS_PORT", "14580")),
    call_sign: System.get_env("MC_EMCOMM_APRS_CALLSIGN", "WB2EOC"),
    passcode: System.get_env("MC_EMCOMM_APRS_PASSCODE", "-1"),
    radius_km: String.to_integer(System.get_env("MC_EMCOMM_APRS_RADIUS_KM", "25"))
  ]

# ## MCP connector (SPEC.md §28)
#
# MC_EMCOMM_MCP_ENABLED turns the connector on (defaults on in dev and test,
# off in prod until an operator opts in). MC_EMCOMM_MCP_RESOURCE_URL is the
# canonical identifier of the MCP endpoint and the audience every access token
# is bound to; MC_EMCOMM_OAUTH_ISSUER is the authorization server's issuer
# URL. Both default to the public origin (PHX_HOST) in prod and to localhost
# elsewhere. TTLs are seconds; the rate limit is requests per minute. The
# optional static client is the "Advanced settings" path in Claude's
# custom-connector dialog.
if config_env() != :test do
  # config/test.exs is authoritative for the suite; the environment is only
  # consulted in dev and prod.
  mcp_default_enabled = if config_env() == :prod, do: "false", else: "true"

  mcp_origin =
    if config_env() == :prod,
      do: "https://" <> (System.get_env("PHX_HOST") || "example.com"),
      else: "http://localhost:4000"

  mcp_env_int = fn name, default ->
    String.to_integer(System.get_env(name, Integer.to_string(default)))
  end

  mcp_static_client_id = System.get_env("MC_EMCOMM_MCP_STATIC_CLIENT_ID")
  mcp_static_client_secret = System.get_env("MC_EMCOMM_MCP_STATIC_CLIENT_SECRET")

  config :mc_emcomm, :mcp,
    enabled: System.get_env("MC_EMCOMM_MCP_ENABLED", mcp_default_enabled) in ~w(true 1),
    resource_url: System.get_env("MC_EMCOMM_MCP_RESOURCE_URL", mcp_origin <> "/mcp"),
    issuer: System.get_env("MC_EMCOMM_OAUTH_ISSUER", mcp_origin),
    access_token_ttl: mcp_env_int.("MC_EMCOMM_MCP_ACCESS_TOKEN_TTL", 900),
    refresh_token_ttl: mcp_env_int.("MC_EMCOMM_MCP_REFRESH_TOKEN_TTL", 2_592_000),
    auth_code_ttl: mcp_env_int.("MC_EMCOMM_MCP_AUTH_CODE_TTL", 60),
    rate_limit: mcp_env_int.("MC_EMCOMM_MCP_RATE_LIMIT", 120)

  # Config.config/3 deep-merges keyword lists, so only set the static client
  # keys when they are present; the config.exs / test.exs defaults otherwise
  # stay in force (test.exs configures a static client of its own).
  if mcp_static_client_id do
    config :mc_emcomm, :mcp,
      static_client_id: mcp_static_client_id,
      static_client_secret: mcp_static_client_secret
  end
end

# ## Using releases
#
# If you use `mix release`, you need to explicitly enable the server
# by passing the PHX_SERVER=true when you start it:
#
#     PHX_SERVER=true bin/mc_emcomm start
#
# Alternatively, you can use `mix phx.gen.release` to generate a `bin/server`
# script that automatically sets the env var above.
if System.get_env("PHX_SERVER") do
  config :mc_emcomm, McEmcommWeb.Endpoint, server: true
end

config :mc_emcomm, McEmcommWeb.Endpoint,
  http: [port: String.to_integer(System.get_env("PORT", "4000"))]

if config_env() == :dev do
  # Reload browser tabs when matching files change.
  config :mc_emcomm, McEmcommWeb.Endpoint,
    live_reload: [
      web_console_logger: true,
      patterns: [
        # Static assets, except user uploads
        ~r"priv/static/(?!uploads/).*\.(js|css|png|jpeg|jpg|gif|svg)$"E,
        # Gettext translations
        ~r"priv/gettext/.*\.po$"E,
        # Router, Controllers, LiveViews and LiveComponents
        ~r"lib/mc_emcomm_web/router\.ex$"E,
        ~r"lib/mc_emcomm_web/(controllers|live|components)/.*\.(ex|heex)$"E
      ]
    ]
end

if config_env() == :prod do
  database_url =
    System.get_env("DATABASE_URL") ||
      raise """
      environment variable DATABASE_URL is missing.
      For example: ecto://USER:PASS@HOST/DATABASE
      """

  maybe_ipv6 = if System.get_env("ECTO_IPV6") in ~w(true 1), do: [:inet6], else: []

  # ## Database TLS (DigitalOcean Managed PostgreSQL)
  #
  # DigitalOcean's managed PostgreSQL only accepts TLS connections. Ecto
  # ignores `?sslmode=` in the URL, so TLS is switched on here:
  #
  #   * DATABASE_CA_CERT_FILE: path to the cluster CA certificate
  #     (`doctl databases get-ca`). The server certificate is then verified
  #     against it and the host name in DATABASE_URL.
  #   * DATABASE_SSL=true without a CA file: TLS, verified against the OS
  #     trust store.
  #   * neither: plain TCP (a local PostgreSQL).
  db_ca_file = System.get_env("DATABASE_CA_CERT_FILE")
  db_host = URI.parse(database_url).host

  db_ssl =
    cond do
      db_ca_file not in [nil, ""] ->
        [
          verify: :verify_peer,
          cacertfile: db_ca_file,
          server_name_indication: String.to_charlist(db_host || ""),
          customize_hostname_check: [
            match_fun: :public_key.pkix_verify_hostname_match_fun(:https)
          ]
        ]

      System.get_env("DATABASE_SSL") in ~w(true 1) ->
        [
          verify: :verify_peer,
          cacerts: :public_key.cacerts_get(),
          server_name_indication: String.to_charlist(db_host || ""),
          customize_hostname_check: [
            match_fun: :public_key.pkix_verify_hostname_match_fun(:https)
          ]
        ]

      true ->
        false
    end

  config :mc_emcomm, McEmcomm.Repo,
    ssl: db_ssl,
    url: database_url,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "10"),
    # For machines with several cores, consider starting multiple pools of `pool_size`
    # pool_count: 4,
    socket_options: maybe_ipv6

  # The secret key base is used to sign/encrypt cookies and other secrets.
  # A default value is used in config/dev.exs and config/test.exs but you
  # want to use a different value for prod and you most likely don't want
  # to check this value into version control, so we use an environment
  # variable instead.
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      environment variable SECRET_KEY_BASE is missing.
      You can generate one by calling: mix phx.gen.secret
      """

  host = System.get_env("PHX_HOST") || "example.com"

  config :mc_emcomm, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  config :mc_emcomm, McEmcommWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    http: [
      # Enable IPv6 and bind on all interfaces.
      # Set it to  {0, 0, 0, 0, 0, 0, 0, 1} for local network only access.
      # See the documentation on https://bandit.hexdocs.pm/Bandit.html#t:options/0
      # for details about using IPv6 vs IPv4 and loopback vs public addresses.
      ip: {0, 0, 0, 0, 0, 0, 0, 0}
    ],
    secret_key_base: secret_key_base

  # ## SSL Support
  #
  # To get SSL working, you will need to add the `https` key
  # to your endpoint configuration:
  #
  #     config :mc_emcomm, McEmcommWeb.Endpoint,
  #       https: [
  #         ...,
  #         port: 443,
  #         cipher_suite: :strong,
  #         keyfile: System.get_env("SOME_APP_SSL_KEY_PATH"),
  #         certfile: System.get_env("SOME_APP_SSL_CERT_PATH")
  #       ]
  #
  # The `cipher_suite` is set to `:strong` to support only the
  # latest and more secure SSL ciphers. This means old browsers
  # and clients may not be supported. You can set it to
  # `:compatible` for wider support.
  #
  # `:keyfile` and `:certfile` expect an absolute path to the key
  # and cert in disk or a relative path inside priv, for example
  # "priv/ssl/server.key". For all supported SSL configuration
  # options, see https://plug.hexdocs.pm/Plug.SSL.html#configure/1
  #
  # We also recommend setting `force_ssl` in your config/prod.exs,
  # ensuring no data is ever sent via http, always redirecting to https:
  #
  #     config :mc_emcomm, McEmcommWeb.Endpoint,
  #       force_ssl: [hsts: true]
  #
  # Check `Plug.SSL` for all available options in `force_ssl`.

  # ## Mailer, Resend and inbound webhooks
  #
  # RESEND_API_KEY feeds the Swoosh adapter (outbound mail).
  # RESEND_WEBHOOK_SECRET verifies inbound webhook signatures.
  config :mc_emcomm, McEmcomm.Mailer, api_key: System.fetch_env!("RESEND_API_KEY")
  # MAIL_FROM must be an address on a domain verified in Resend.
  config :mc_emcomm, mail_from: System.fetch_env!("MAIL_FROM")
  config :mc_emcomm, resend_webhook_secret: System.fetch_env!("RESEND_WEBHOOK_SECRET")

  # ## Object storage
  #
  # The private S3-compatible bucket (DigitalOcean Spaces). AWS_ACCESS_KEY_ID,
  # AWS_SECRET_ACCESS_KEY (a Spaces key), AWS_REGION (e.g. nyc3) and
  # AWS_ENDPOINT_URL_S3 (https://REGION.digitaloceanspaces.com) drive ReqS3
  # itself and are read directly from the environment by req_s3 (§11).
  # BUCKET_NAME is the Space name.
  config :mc_emcomm, s3_bucket: System.fetch_env!("BUCKET_NAME")

  # ## Metrics
  #
  # Private Prometheus listener; scraped over the private network only.
  config :mc_emcomm, :metrics_port, String.to_integer(System.get_env("METRICS_PORT") || "9091")

  # ## OpenTelemetry
  #
  # The OTLP exporter reads OTEL_EXPORTER_OTLP_ENDPOINT / _HEADERS / _PROTOCOL
  # itself; we only turn tracing on when an endpoint is configured so a
  # deployment without a collector stays quiet.
  if System.get_env("OTEL_EXPORTER_OTLP_ENDPOINT") do
    config :opentelemetry, traces_exporter: :otlp
  end

  # ## Logging
  #
  # JSON logs with request and trace correlation ids.
  config :logger, :default_handler,
    formatter: {LoggerJSON.Formatters.Basic, metadata: [:request_id, :trace_id, :span_id]}
end

if config_env() == :dev do
  # Optional in dev: set RESEND_WEBHOOK_SECRET to exercise the webhook against
  # a real Resend account. Outbound mail stays on the local adapter regardless.
  config :mc_emcomm,
    resend_webhook_secret:
      System.get_env("RESEND_WEBHOOK_SECRET", "whsec_" <> Base.encode64("dev-webhook-secret"))
end
