defmodule McEmcommWeb.ActiveNet do
  @moduledoc """
  Keeps `@active_net` (the most recent `McEmcomm.Net.NetSession` on the air,
  or `nil`) current in every LiveView so the header can light up the emblem
  and link to that net (`McEmcommWeb.Layouts.app/1`).

  Mounted in every `live_session`. It subscribes to `McEmcomm.Net.subscribe_nets/0`
  and re-checks the flag when a net starts or ends; other `{:nets_changed, _}`
  reasons (check-ins, keyword edits) cannot change it and are dropped. The
  hook halts on those messages, so a LiveView that needs them must handle
  them in a hook of its own attached before this one: `attach_before/3`.
  """

  import Phoenix.Component, only: [assign: 3]
  import Phoenix.LiveView, only: [attach_hook: 4, connected?: 1, detach_hook: 3]

  alias McEmcomm.Net

  def on_mount(:default, _params, _session, socket) do
    if connected?(socket), do: Net.subscribe_nets()

    {:cont,
     socket
     |> assign(:active_net, Net.latest_active_session())
     |> attach_hook(:active_net, :handle_info, &handle_nets_changed/2)}
  end

  @doc """
  Attaches a `:handle_info` hook ahead of this module's, so `fun` sees every
  `{:nets_changed, reason}` before it is halted. `fun` must return
  `{:cont, socket}` for those messages so `@active_net` stays current.
  """
  def attach_before(socket, name, fun) when is_atom(name) and is_function(fun, 2) do
    socket
    |> detach_hook(:active_net, :handle_info)
    |> attach_hook(name, :handle_info, fun)
    |> attach_hook(:active_net, :handle_info, &handle_nets_changed/2)
  end

  defp handle_nets_changed({:nets_changed, reason}, socket)
       when reason in [:session_started, :session_ended] do
    {:halt, assign(socket, :active_net, Net.latest_active_session())}
  end

  defp handle_nets_changed({:nets_changed, _reason}, socket), do: {:halt, socket}
  defp handle_nets_changed(_message, socket), do: {:cont, socket}
end
