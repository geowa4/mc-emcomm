defmodule McEmcomm.Storage do
  @moduledoc """
  Public entry point for private S3 bucket (DigitalOcean Spaces) access (§11). Dispatches to
  `:storage_client` (`McEmcomm.Storage.S3` in dev/prod, `McEmcomm.StorageMock`
  in test — see `config/test.exs` and §18 "Tests MUST stub the presign
  functions") so every call site here works unchanged under either.
  """

  @doc "Generates a collision-resistant object key under `prefix`, keeping the original extension."
  @spec build_key(String.t(), String.t()) :: String.t()
  def build_key(prefix, filename) do
    ext = filename |> Path.extname() |> String.downcase()
    "#{prefix}/#{Ecto.UUID.generate()}#{ext}"
  end

  @doc "Presigned POST form for an `allow_upload(external: ...)` upload target."
  def presign_upload(key, content_type), do: client().presign_upload(key, content_type)

  @download_url_ttl_seconds 300

  @doc "Short-lived signed GET URL for viewing/downloading an object."
  def presign_download_url(key), do: client().presign_download_url(key)

  @doc "How long a `presign_download_url/1` link stays valid (§11)."
  @spec download_url_ttl_seconds() :: pos_integer()
  def download_url_ttl_seconds, do: @download_url_ttl_seconds

  @doc """
  Reads an object's bytes into memory (used to parse an uploaded GPX file,
  §31). Uploads are capped at 8 MB (§11), which bounds what this returns.
  """
  @spec get_object(String.t()) :: {:ok, binary()} | {:error, term()}
  def get_object(key), do: client().get_object(key)

  @doc "Permanently deletes an object (used when purging uploads no record references any longer, §20)."
  def delete_object(key), do: client().delete_object(key)

  @doc """
  Deletes the objects that the `before` records referenced through `fields`
  and that none of the `remaining` records still does.
  """
  def delete_unreferenced(before, remaining, fields) do
    kept = MapSet.new(for record <- remaining, field <- fields, do: Map.get(record, field))

    for record <- before,
        field <- fields,
        key = Map.get(record, field),
        key && not MapSet.member?(kept, key),
        do: delete_object(key)

    :ok
  end

  @doc "Server-side copy of an object to a new key (used when copying an operation's attachments)."
  def copy_object(source_key, destination_key),
    do: client().copy_object(source_key, destination_key)

  defp client, do: Application.get_env(:mc_emcomm, :storage_client, McEmcomm.Storage.S3)
end
