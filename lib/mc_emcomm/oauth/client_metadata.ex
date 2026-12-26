defmodule McEmcomm.OAuth.ClientMetadata do
  @moduledoc """
  Client ID Metadata Documents (SPEC.md §28): a client whose `client_id` is an
  `https` URL serving a JSON description of itself, so that it needs no row in
  `oauth_clients`. Such a client is always public (`none` + PKCE).

  The URL and the document are both untrusted. The fetch is
  `McEmcomm.OAuth.ClientMetadata.HTTP`, which defends against server-side
  request forgery; this module decides which URLs are worth fetching and which
  documents describe a client.
  """

  alias McEmcomm.OAuth
  alias McEmcomm.OAuth.Client

  # `oauth_authorization_codes` and `oauth_tokens` hold these as varchar(255).
  @max_length 255
  @max_name_length 160

  @type error :: :invalid_url | :invalid_document | term()

  @doc """
  Whether a `client_id` names a metadata document: `https` on port 443, a
  host name (not an address), a path without dot segments, and no userinfo,
  query, or fragment.
  """
  @spec url?(term()) :: boolean()
  def url?("https://" <> _ = url) when byte_size(url) <= @max_length do
    case URI.new(url) do
      {:ok, %URI{userinfo: nil, query: nil, fragment: nil, port: 443, host: host, path: path}}
      when is_binary(host) and host != "" and is_binary(path) and path != "/" ->
        host_name?(host) and not dot_segments?(path)

      _ ->
        false
    end
  end

  def url?(_url), do: false

  defp host_name?(host),
    do: match?({:error, _}, :inet.parse_address(String.to_charlist(host)))

  defp dot_segments?(path),
    do: path |> String.split("/") |> Enum.any?(&(URI.decode(&1) in [".", ".."]))

  @doc """
  The client with no document fetched, for the token and revocation endpoints:
  a public client, whose codes and tokens are bound to its URL.
  """
  @spec public_client(String.t()) :: Client.t()
  def public_client(url) do
    %Client{client_id: url, token_endpoint_auth_method: "none", source: :metadata_document}
  end

  @doc "Fetches the document at `url` and builds the client it describes."
  @spec fetch(String.t()) :: {:ok, Client.t()} | {:error, error()}
  def fetch(url) do
    with true <- url?(url) || {:error, :invalid_url},
         {:ok, body} <- fetcher().fetch(url) do
      parse(url, body)
    end
  end

  # The redirect URIs are filtered, not refused as a whole: a client may list
  # callbacks for other servers beside the ones this one accepts.
  defp parse(url, body) do
    with {:ok, %{"client_id" => ^url, "redirect_uris" => uris} = document} <- Jason.decode(body),
         name when is_binary(name) <- document["client_name"],
         true <- String.trim(name) != "" and String.length(name) <= @max_name_length,
         true <- public?(document),
         true <- lists?(document["grant_types"], "authorization_code"),
         true <- lists?(document["response_types"], "code"),
         [_ | _] = allowed <- allowed_redirect_uris(uris) do
      {:ok, %{public_client(url) | client_name: name, redirect_uris: allowed}}
    else
      _ -> {:error, :invalid_document}
    end
  end

  # A shared secret cannot be published, and `private_key_jwt` is not offered.
  defp public?(document) do
    document["token_endpoint_auth_method"] in [nil, "none"] and
      not Map.has_key?(document, "client_secret")
  end

  defp lists?(nil, _required), do: true
  defp lists?(values, required), do: is_list(values) and required in values

  defp allowed_redirect_uris(uris) when is_list(uris) do
    Enum.filter(uris, fn uri ->
      OAuth.allowed_redirect_uri?(uri) and byte_size(uri) <= @max_length
    end)
  end

  defp allowed_redirect_uris(_uris), do: []

  defp fetcher do
    Application.get_env(
      :mc_emcomm,
      :client_metadata_fetcher,
      McEmcomm.OAuth.ClientMetadata.HTTP
    )
  end
end
