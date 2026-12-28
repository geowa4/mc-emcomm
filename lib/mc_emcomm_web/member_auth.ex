defmodule McEmcommWeb.MemberAuth do
  @moduledoc """
  LiveView `on_mount` hooks for the `:member`, `:profile`, and `:admin` tiers
  (spec §3).

  Each hook first mounts `current_scope` exactly as
  `McEmcommWeb.UserAuth.on_mount(:require_authenticated, ...)` does, then
  layers on the membership/admin check. Enforcing this in `on_mount` (rather
  than only hiding UI) is what makes `/app/*` and `/admin/*` actually
  unreachable for the wrong tier, not merely unlinked.

  A page can stay open long after it was mounted, so the hooks also check
  the tier again, against the database, before every event it handles.
  """

  use McEmcommWeb, :verified_routes

  import Phoenix.Controller, only: [put_flash: 3, redirect: 2]
  import Plug.Conn, only: [halt: 1]

  alias McEmcomm.Accounts.Scope

  @doc """
  Plug for non-LiveView routes that require an administrator.

  Used for LiveDashboard, which exposes process state, ETS contents, and the
  application environment (which in production holds the Resend API key, the
  webhook secret, and the database URL). Registration is open to the public,
  so authentication alone is not a sufficient gate there.

  Runs after `McEmcommWeb.UserAuth.fetch_current_scope_for_user/2`, which the
  `:browser` pipeline already includes.
  """
  @spec require_admin_user(Plug.Conn.t(), keyword()) :: Plug.Conn.t()
  def require_admin_user(conn, _opts) do
    if Scope.admin?(conn.assigns[:current_scope]) do
      conn
    else
      conn
      |> put_flash(:error, "You must be an administrator to access this page.")
      |> redirect(to: ~p"/")
      |> halt()
    end
  end

  @doc false
  def on_mount(:require_member, params, session, socket) do
    case McEmcommWeb.UserAuth.on_mount(:require_authenticated, params, session, socket) do
      {:cont, socket} ->
        require_tier(
          socket,
          &(Scope.approved_member?(&1) or Scope.admin?(&1)),
          "You must be an approved member to access this page."
        )

      halt ->
        halt
    end
  end

  # The member's own profile, which they may fill in while they wait for
  # approval. Nothing else under `/app` is open to a pending member.
  def on_mount(:require_profile, params, session, socket) do
    case McEmcommWeb.UserAuth.on_mount(:require_authenticated, params, session, socket) do
      {:cont, socket} ->
        require_tier(
          socket,
          &(Scope.profile_holder?(&1) or Scope.admin?(&1)),
          "You must be an approved member to access this page."
        )

      halt ->
        halt
    end
  end

  def on_mount(:require_admin, params, session, socket) do
    case McEmcommWeb.UserAuth.on_mount(:require_authenticated, params, session, socket) do
      {:cont, socket} ->
        require_tier(
          socket,
          &Scope.admin?/1,
          "You must be an administrator to access this page."
        )

      halt ->
        halt
    end
  end

  defp require_tier(socket, permitted?, message) do
    if permitted?.(socket.assigns.current_scope),
      do: {:cont, recheck_on_events(socket, permitted?, message)},
      else: {:halt, deny(socket, message)}
  end

  defp recheck_on_events(socket, permitted?, message) do
    Phoenix.LiveView.attach_hook(socket, :recheck_tier, :handle_event, fn _event,
                                                                          _params,
                                                                          socket ->
      scope = Scope.refresh(socket.assigns.current_scope)

      if permitted?.(scope),
        do: {:cont, Phoenix.Component.assign(socket, :current_scope, scope)},
        else: {:halt, deny(socket, message)}
    end)
  end

  defp deny(socket, message) do
    socket
    |> Phoenix.LiveView.put_flash(:error, message)
    |> Phoenix.LiveView.redirect(to: ~p"/")
  end
end
