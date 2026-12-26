defmodule McEmcomm.Callsigns.Client do
  @moduledoc """
  Behaviour for asking one lookup service about a normalized call sign (§34).
  Tests stub it (`McEmcomm.CallsignMock`, see `test/support/mocks.ex` and
  `:callsign_client` in `config/test.exs`) so that no test reaches the network.
  """

  @type service :: :callook | :hamdb

  @doc "The service's decoded JSON answer."
  @callback fetch(service(), call_sign :: String.t()) :: {:ok, map()} | {:error, term()}
end
