defmodule McEmcomm.OAuth.ClientMetadataTest do
  use McEmcomm.DataCase, async: true

  import Mox

  alias McEmcomm.OAuth.Client
  alias McEmcomm.OAuth.ClientMetadata
  alias McEmcomm.OAuth.Clients
  alias McEmcomm.OAuthFixtures

  setup :verify_on_exit!

  @url "https://client.example/oauth/metadata.json"

  defp serve(overrides) do
    document =
      Map.merge(
        %{
          "client_id" => @url,
          "client_name" => "Example",
          "redirect_uris" => [OAuthFixtures.claude_callback()]
        },
        overrides
      )

    expect(McEmcomm.ClientMetadataMock, :fetch, fn @url -> {:ok, Jason.encode!(document)} end)
  end

  describe "url?/1" do
    test "takes an https URL with a path on a named host" do
      assert ClientMetadata.url?(@url)
      assert ClientMetadata.url?("https://client.example:443/c")
    end

    test "refuses everything else" do
      for url <- [
            nil,
            "abc123",
            "http://client.example/c",
            "https://client.example",
            "https://client.example/",
            "https://client.example:8443/c",
            "https://user@client.example/c",
            "https://client.example/c?x=1",
            "https://client.example/c#frag",
            "https://client.example/a/../c",
            "https://client.example/a/%2e%2E/c",
            "https://127.0.0.1/c",
            "https://[::1]/c",
            "https://client.example/c d",
            "https://client.example/" <> String.duplicate("a", 255)
          ] do
        refute ClientMetadata.url?(url), inspect(url)
      end
    end
  end

  describe "resolve/1" do
    test "builds a public client from the document, keeping only allowed redirect URIs" do
      serve(%{
        "redirect_uris" => ["https://elsewhere.example/cb", "http://localhost/callback"],
        "token_endpoint_auth_method" => "none"
      })

      assert {:ok, %Client{client_id: @url, client_name: "Example"} = client} =
               Clients.resolve(@url)

      assert client.redirect_uris == ["http://localhost/callback"]
      assert Clients.redirect_uri_allowed?(client, "http://localhost:5555/callback")
      refute Clients.redirect_uri_allowed?(client, "https://elsewhere.example/cb")
      refute Clients.redirect_uri_allowed?(client, OAuthFixtures.claude_callback())
      assert Clients.authenticate(client, nil) == :ok
      assert Clients.authenticate(client, "s") == {:error, :invalid_client}
    end

    test "refuses documents that do not describe an acceptable public client" do
      for overrides <- [
            %{"client_id" => "https://other.example/c"},
            %{"client_name" => nil},
            %{"client_name" => " "},
            %{"client_name" => String.duplicate("n", 161)},
            %{"redirect_uris" => []},
            %{"redirect_uris" => "https://claude.ai/api/mcp/auth_callback"},
            %{"redirect_uris" => [42, "https://elsewhere.example/cb"]},
            %{"token_endpoint_auth_method" => "client_secret_post"},
            %{"token_endpoint_auth_method" => "private_key_jwt"},
            %{"client_secret" => "s"},
            %{"grant_types" => ["client_credentials"]},
            %{"response_types" => "code"}
          ] do
        serve(overrides)
        assert Clients.resolve(@url) == {:error, :invalid_document}, inspect(overrides)
      end
    end

    test "refuses a body that is not a JSON object, and passes on a failed fetch" do
      expect(McEmcomm.ClientMetadataMock, :fetch, fn _ -> {:ok, "[1]"} end)
      assert Clients.resolve(@url) == {:error, :invalid_document}

      expect(McEmcomm.ClientMetadataMock, :fetch, fn _ -> {:error, :forbidden_address} end)
      assert Clients.resolve(@url) == {:error, :forbidden_address}
    end

    test "fetch/1 reads nothing" do
      assert {:ok, %Client{source: :metadata_document, token_endpoint_auth_method: "none"}} =
               Clients.fetch(@url)

      assert Clients.fetch("https://127.0.0.1/c") == :error
    end
  end
end
