defmodule McEmcomm.RuntimeConfigTest do
  # Evaluates config/runtime.exs as :prod with controlled environment
  # variables, to check the DigitalOcean wiring (managed PostgreSQL TLS,
  # Spaces bucket). Synchronous: it mutates the OS environment.
  use ExUnit.Case, async: false

  @base %{
    "DATABASE_URL" => "ecto://app:pw@db-host.example.com:25060/mc_emcomm_prod",
    "SECRET_KEY_BASE" => String.duplicate("a", 64),
    "RESEND_API_KEY" => "re_test",
    "MAIL_FROM" => "noreply@example.com",
    "RESEND_WEBHOOK_SECRET" => "whsec_test",
    "BUCKET_NAME" => "mc-emcomm-stage",
    "PHX_HOST" => "stage.example.com"
  }
  @optional ~w(DATABASE_CA_CERT_FILE DATABASE_SSL POOL_SIZE)

  defp load(extra \\ %{}) do
    env = Map.merge(@base, extra)
    names = Map.keys(@base) ++ @optional
    saved = Map.new(names, &{&1, System.get_env(&1)})
    Enum.each(@optional, &System.delete_env/1)
    Enum.each(env, fn {k, v} -> System.put_env(k, v) end)

    try do
      Config.Reader.read!("config/runtime.exs", env: :prod, target: :host)
    after
      Enum.each(saved, fn
        {k, nil} -> System.delete_env(k)
        {k, v} -> System.put_env(k, v)
      end)
    end
  end

  defp repo(config), do: config |> Keyword.fetch!(:mc_emcomm) |> Keyword.fetch!(McEmcomm.Repo)

  test "plain TCP without TLS settings" do
    assert repo(load())[:ssl] == false
  end

  test "DATABASE_CA_CERT_FILE verifies the managed cluster certificate" do
    ssl = repo(load(%{"DATABASE_CA_CERT_FILE" => "/etc/mc-emcomm/ca-certificate.crt"}))[:ssl]
    assert ssl[:verify] == :verify_peer
    assert ssl[:cacertfile] == "/etc/mc-emcomm/ca-certificate.crt"
    assert ssl[:server_name_indication] == ~c"db-host.example.com"
  end

  test "DATABASE_SSL=true verifies against the system trust store" do
    ssl = repo(load(%{"DATABASE_SSL" => "true"}))[:ssl]
    assert ssl[:verify] == :verify_peer
    assert is_list(ssl[:cacerts])
  end

  test "the Space name comes from BUCKET_NAME" do
    config = load()
    assert config |> Keyword.fetch!(:mc_emcomm) |> Keyword.fetch!(:s3_bucket) == "mc-emcomm-stage"
  end
end
