defmodule McEmcommWeb.RoutePolicyTest do
  @moduledoc """
  Who can reach each route. Everything is behind a tier by its path; a route
  outside `/app` and `/admin` fails here until it is listed as open.
  """
  use ExUnit.Case, async: true

  alias McEmcommWeb.Router

  # Reachable without logging in.
  @open ~w(/ /about /training /resources /calendar /donations /operations /operations/:id
           /robots.txt /sitemap.xml /healthz/live /healthz/ready /healthz/version
           /users/register /users/log-in /users/log-in/:token /users/log-out /users/two-factor)

  # Any logged-in account, approved or not.
  @logged_in ~w(/a/:public_id/s /oauth/authorize /users/settings
                /users/settings/confirm-email/:token /users/settings/emails/:token
                /users/settings/two-factor /users/update-password)

  # Called by machines: no session, so no CSRF token to check.
  @machine ~w(/webhooks/resend /mcp /oauth/register /oauth/token /oauth/revoke
              /.well-known/oauth-protected-resource /.well-known/oauth-protected-resource/mcp
              /.well-known/oauth-authorization-server)

  @stateless ~w(/robots.txt /sitemap.xml /healthz/live /healthz/ready /healthz/version)

  setup_all do
    routes =
      for route <- Router.__routes__() do
        method = route.verb |> to_string() |> String.upcase()
        path = String.replace(route.path, ~r/:\w+/, "1")

        %{pipe_through: pipes} =
          info = Phoenix.Router.route_info(Router, method, path, "localhost")

        {session, hooks} =
          case info do
            %{phoenix_live_view: {_, _, _, %{name: name, extra: %{on_mount: hooks}}}} ->
              {name, Enum.map(hooks, & &1.id)}

            _controller ->
              {nil, []}
          end

        %{path: route.path, method: method, pipes: pipes, session: session, hooks: hooks}
      end

    %{routes: routes}
  end

  test "a route is under a tier or listed", %{routes: routes} do
    unlisted =
      for %{path: path} <- routes,
          tier(path) == nil,
          path not in (@open ++ @logged_in ++ @machine),
          uniq: true,
          do: path

    assert unlisted == [], "decide who may reach these and list them, or move them under a tier"
  end

  test "each tier has its live_session, its HTTP plug, and its on_mount hook", %{routes: routes} do
    for route <- routes, tier = tier(route.path) do
      {session, hook, plugs} = tier
      assert plugs -- route.pipes == [], route.path
      # LiveDashboard's own assets are plain requests behind the same plugs.
      if session != :live_dashboard,
        do: assert({route.path, route.session} == {route.path, session})

      if hook, do: assert(hd(route.hooks) == hook, route.path)
    end
  end

  test "pages for any account require login over HTTP and over the socket", %{routes: routes} do
    for %{path: path} = route when path in @logged_in <- routes do
      assert :require_authenticated_user in route.pipes or :sighting in route.pipes, path
      if route.session, do: assert({McEmcommWeb.UserAuth, :require_authenticated} in route.hooks)
    end
  end

  test "machine endpoints have no browser session, and all pages do", %{routes: routes} do
    for %{path: path, pipes: pipes} <- routes, path not in @stateless do
      assert :browser in pipes == path not in @machine, path
    end

    # GET and DELETE answer 405 and OPTIONS is the preflight.
    assert [%{pipes: [:mcp_api, :mcp_auth]}] =
             Enum.filter(routes, &(&1.path == "/mcp" and &1.method == "POST"))
  end

  test "every live_session keeps the on-air indicator current", %{routes: routes} do
    for %{session: session, hooks: hooks} when session not in [nil, :live_dashboard] <- routes do
      assert {McEmcommWeb.ActiveNet, :default} in hooks, inspect(session)
    end
  end

  # Pending members too (SPEC §3), and only here.
  defp tier("/app/profile"),
    do:
      {:profile, {McEmcommWeb.MemberAuth, :require_profile},
       [:browser, :require_authenticated_user]}

  defp tier("/app" <> _),
    do:
      {:member, {McEmcommWeb.MemberAuth, :require_member},
       [:browser, :require_authenticated_user]}

  defp tier("/admin" <> _),
    do:
      {:admin, {McEmcommWeb.MemberAuth, :require_admin}, [:browser, :require_authenticated_user]}

  defp tier("/dev" <> _),
    do: {:live_dashboard, nil, [:browser, :require_authenticated_user, :require_admin_user]}

  defp tier(_path), do: nil
end
