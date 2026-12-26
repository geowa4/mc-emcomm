defmodule McEmcomm.OAuth.ClientMetadata.Fetcher do
  @moduledoc """
  Behaviour for reading a client ID metadata document (SPEC.md §28). Tests
  stub it (`McEmcomm.ClientMetadataMock`) instead of reaching the network.
  """

  @callback fetch(url :: String.t()) :: {:ok, body :: binary()} | {:error, term()}
end
