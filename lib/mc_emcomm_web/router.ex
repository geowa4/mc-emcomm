defmodule McEmcommWeb.Router do
  use McEmcommWeb, :router

  import McEmcommWeb.MemberAuth, only: [require_admin_user: 2]
  import McEmcommWeb.UserAuth

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {McEmcommWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug McEmcommWeb.Plugs.ContentSecurityPolicy
    plug :put_no_store_cache_control
    plug :fetch_current_scope_for_user
  end

  # Every HTML response carries a per-request CSP nonce, a CSRF token, and the
  # session cookie, so no shared cache (CDN or otherwise) may ever store one.
  # Serving a cached page would reuse nonces across users and leak tokens.
  defp put_no_store_cache_control(conn, _opts) do
    put_resp_header(conn, "cache-control", "no-store")
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  # The MCP connector and its OAuth authorization server (SPEC.md §28): JSON
  # in, JSON out, no browser session, no CSRF. Always on. No `:accepts` here:
  # MCP clients send `application/json, text/event-stream` and the response is
  # always JSON.
  pipeline :mcp_api do
    plug McEmcommWeb.Plugs.MCPCors
    plug McEmcommWeb.Plugs.MCPRateLimit, key: :ip
  end

  # Bearer authentication for the MCP endpoint itself, then a second, per-token
  # limiter so one credential cannot consume another's budget.
  pipeline :mcp_auth do
    plug McEmcommWeb.Plugs.MCPAuth
    plug McEmcommWeb.Plugs.MCPRateLimit, key: :token
  end

  # Inbound webhooks are authenticated by signature, not by session.
  pipeline :resend_webhook do
    plug :accepts, ["json"]
    plug McEmcommWeb.Plugs.VerifyResendSignature
  end

  # The asset sighting page. It is behind login so every sighting names the
  # account that made it: an anonymous scan is sent to log in and comes back
  # here. Update point 0 (spec §9) then records the sighting row before the
  # LiveView plug, from the disconnected conn, so the visit is captured even
  # if the socket never connects.
  pipeline :sighting do
    plug :put_noindex_header
    plug :require_authenticated_user
    plug McEmcommWeb.Plugs.RecordSighting
  end

  # The sighting page is a QR-code scan target, not a search result. The
  # header reaches crawlers that never parse a page's robots meta tag, and
  # goes out on the redirect to the login page as well; robots.txt disallows
  # the prefix too.
  defp put_noindex_header(conn, _opts) do
    put_resp_header(conn, "x-robots-tag", "noindex, nofollow")
  end

  scope "/", McEmcommWeb do
    pipe_through :browser

    get "/", PageController, :home
  end

  ## Public (§8 :public live_session)

  scope "/", McEmcommWeb do
    pipe_through :browser

    live_session :public,
      on_mount: [{McEmcommWeb.UserAuth, :mount_current_scope}, McEmcommWeb.ActiveNet] do
      live "/about", PublicLive.About, :show
      live "/training", PublicLive.Training, :show
      live "/resources", PublicLive.Resources, :show
      live "/calendar", PublicLive.Calendar, :show
      live "/donations", PublicLive.Donations, :show
      live "/operations", OperationLive.PublicIndex, :index
      live "/operations/:id", OperationLive.PublicShow, :show
    end
  end

  scope "/", McEmcommWeb do
    pipe_through [:browser, :sighting]

    live_session :sighting,
      on_mount: [{McEmcommWeb.UserAuth, :require_authenticated}, McEmcommWeb.ActiveNet] do
      live "/a/:public_id/s", SightingLive.Show, :show
    end
  end

  ## Member portal (§8 :member live_session, approved members + admins)
  #
  # The plug rejects anonymous visitors at the HTTP request so the requested
  # path is stored for after login; the on_mount hooks repeat the check for
  # navigation over the socket and add the membership test.

  scope "/app", McEmcommWeb do
    pipe_through [:browser, :require_authenticated_user]

    live_session :member,
      on_mount: [{McEmcommWeb.MemberAuth, :require_member}, McEmcommWeb.ActiveNet] do
      live "/", AppLive.Dashboard, :show
      live "/directory", AppLive.Directory, :index
      live "/operations", OperationLive.Index, :index
      live "/operations/:id", OperationLive.Show, :show
      live "/operations/:id/ics-205", OperationLive.RadioPlan, :show
      live "/frequencies", AppLive.Frequencies, :index
      live "/inventory", InventoryLive.Index, :index
      live "/inventory/:public_id", InventoryLive.Show, :show
      live "/net", NetLive.Console, :index
      live "/net/:id", NetLive.Show, :show
    end

    # A member's own profile, open to pending members as well.
    live_session :profile,
      on_mount: [{McEmcommWeb.MemberAuth, :require_profile}, McEmcommWeb.ActiveNet] do
      live "/profile", AppLive.Profile, :show
    end
  end

  ## Admin console (§8 :admin live_session)

  scope "/admin", McEmcommWeb do
    pipe_through [:browser, :require_authenticated_user]

    live_session :admin,
      on_mount: [{McEmcommWeb.MemberAuth, :require_admin}, McEmcommWeb.ActiveNet] do
      live "/", AdminLive.Dashboard, :show
      live "/members", AdminLive.MemberIndex, :index
      live "/positions", AdminLive.PositionIndex, :index
      live "/operations", AdminLive.OperationIndex, :index
      live "/operations/new", AdminLive.OperationIndex, :new
      live "/operations/:id/edit", AdminLive.OperationIndex, :edit
      live "/operations/:id/copy", AdminLive.OperationIndex, :copy
      live "/operations/:id/ics-205", AdminLive.RadioPlan, :edit
      live "/frequencies", AdminLive.FrequencyIndex, :index
      live "/inventory", AdminLive.InventoryIndex, :index
      live "/capabilities", AdminLive.CapabilityIndex, :index
      live "/locations", AdminLive.DefaultLocationIndex, :index
      live "/courses", AdminLive.CourseIndex, :index
      live "/certifications", AdminLive.CertificationIndex, :index
      live "/documents", AdminLive.DocumentIndex, :index
    end
  end

  ## Crawler files (no session, no CSRF; served fresh so they carry the
  ## configured public origin and the current public operations)

  scope "/", McEmcommWeb do
    get "/robots.txt", SeoController, :robots
    get "/sitemap.xml", SeoController, :sitemap
  end

  ## Health checks (no session, no CSRF; liveness has no dependencies)

  scope "/healthz", McEmcommWeb do
    get "/live", HealthController, :live
    get "/ready", HealthController, :ready
    get "/version", HealthController, :version
  end

  ## Inbound webhooks

  scope "/webhooks", McEmcommWeb do
    pipe_through :resend_webhook

    post "/resend", WebhookController, :resend
  end

  ## MCP connector (SPEC.md §28)

  scope "/", McEmcommWeb do
    pipe_through :mcp_api

    # RFC 9728 at the root and at the endpoint's path (clients probe both),
    # RFC 8414 for the authorization server.
    get "/.well-known/oauth-protected-resource", OAuthController, :protected_resource_metadata
    get "/.well-known/oauth-protected-resource/mcp", OAuthController, :protected_resource_metadata
    get "/.well-known/oauth-authorization-server", OAuthController, :authorization_server_metadata

    post "/oauth/register", OAuthController, :register
    post "/oauth/token", OAuthController, :token
    post "/oauth/revoke", OAuthController, :revoke

    options "/oauth/register", OAuthController, :preflight
    options "/oauth/token", OAuthController, :preflight
    options "/oauth/revoke", OAuthController, :preflight
    options "/.well-known/oauth-protected-resource", OAuthController, :preflight
    options "/.well-known/oauth-protected-resource/mcp", OAuthController, :preflight
    options "/.well-known/oauth-authorization-server", OAuthController, :preflight

    # 405 for the GET stream and DELETE session of earlier MCP revisions;
    # OPTIONS is the CORS preflight.
    get "/mcp", MCP.Transport, []
    delete "/mcp", MCP.Transport, []
    options "/mcp", MCP.Transport, []
  end

  scope "/", McEmcommWeb do
    pipe_through [:mcp_api, :mcp_auth]

    post "/mcp", MCP.Transport, []
  end

  # The consent screen is the one browser-session, CSRF-protected piece of
  # the authorization server. An anonymous visitor logs in first and is
  # returned here with the full query string.
  scope "/oauth", McEmcommWeb do
    pipe_through [:browser, :require_authenticated_user]

    live_session :oauth_consent,
      on_mount: [{McEmcommWeb.UserAuth, :require_authenticated}, McEmcommWeb.ActiveNet] do
      live "/authorize", OAuthLive.Consent, :new
    end
  end

  ## LiveDashboard, behind admin authentication in every environment.
  #
  # It exposes process state, ETS contents, and the application environment
  # (Resend API key, webhook secret, database URL in production), so being
  # logged in is not enough: registration is open to the public. Reaching a
  # LiveView in another `live_session` always costs a full HTTP request, so
  # this pipeline is the only way in.

  scope "/dev" do
    pipe_through [:browser, :require_authenticated_user, :require_admin_user]

    import Phoenix.LiveDashboard.Router

    # LiveDashboard renders an inline script and stylesheet of its own; this
    # points it at the nonce McEmcommWeb.Plugs.ContentSecurityPolicy assigned.
    live_dashboard "/dashboard",
      metrics: McEmcommWeb.Telemetry,
      ecto_repos: [McEmcomm.Repo],
      csp_nonce_assign_key: %{img: :csp_nonce, style: :csp_nonce, script: :csp_nonce}
  end

  # Enable the Swoosh mailbox preview in development
  if Application.compile_env(:mc_emcomm, :dev_routes) do
    # The preview is third-party HTML with inline scripts of its own, which our
    # nonce cannot reach, so it gets the browser stack without the CSP. This
    # whole block is compiled in dev only.
    pipeline :dev_browser do
      plug :accepts, ["html"]
      plug :fetch_session
      plug :protect_from_forgery
      plug :put_secure_browser_headers
    end

    scope "/dev" do
      pipe_through :dev_browser

      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end
  end

  ## Authentication routes

  scope "/", McEmcommWeb do
    pipe_through [:browser, :require_authenticated_user]

    live_session :require_authenticated_user,
      on_mount: [{McEmcommWeb.UserAuth, :require_authenticated}, McEmcommWeb.ActiveNet] do
      live "/users/settings", UserLive.Settings, :edit
      live "/users/settings/confirm-email/:token", UserLive.Settings, :confirm_email
      live "/users/settings/emails/:token", UserLive.EmailClaim, :show
      live "/users/settings/two-factor", UserLive.TwoFactor, :edit
    end

    post "/users/update-password", UserSessionController, :update_password
  end

  scope "/", McEmcommWeb do
    pipe_through [:browser]

    live_session :current_user,
      on_mount: [{McEmcommWeb.UserAuth, :mount_current_scope}, McEmcommWeb.ActiveNet] do
      live "/users/register", UserLive.Registration, :new
      live "/users/log-in", UserLive.Login, :new
      live "/users/log-in/:token", UserLive.Confirmation, :new
      live "/users/two-factor", UserLive.TwoFactorChallenge, :new
    end

    post "/users/log-in", UserSessionController, :create
    post "/users/two-factor", UserSessionController, :verify_two_factor
    delete "/users/log-out", UserSessionController, :delete
  end
end
