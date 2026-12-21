defmodule McEmcomm.Storage.S3 do
  @moduledoc """
  Real S3 bucket (DigitalOcean Spaces) access (§11) via `ReqS3`. `LiveView.allow_upload` uses
  `external:` with a presigned POST form from `ReqS3.presign_form/1`;
  viewing uses short-lived URLs from `ReqS3.presign_url/1`. Standard
  `AWS_*`/`AWS_ENDPOINT_URL_S3` env vars drive `ReqS3`.

  Callers should go through `McEmcomm.Storage`, not this module directly —
  that's what lets tests swap in `McEmcomm.StorageMock` (§18).
  """

  @behaviour McEmcomm.Storage.Client

  # Mirrors Phoenix.LiveView's default `:max_file_size` for `allow_upload/3`.
  # `external:` uploads go straight to the bucket, so without a
  # content-length-range condition in the POST policy the browser-side limit
  # would be the only bound on what lands there.
  @max_upload_bytes 8_000_000

  @impl true
  def presign_upload(key, content_type) do
    form =
      ReqS3.presign_form(
        bucket: bucket(),
        key: key,
        content_type: content_type,
        max_size: @max_upload_bytes,
        expires_in: :timer.hours(1)
      )

    # `form.fields` is a list of 2-tuples; JSON (sent to the client as upload
    # entry metadata) can't encode tuples, so normalize to a map here once.
    %{url: form.url, fields: Map.new(form.fields)}
  end

  @impl true
  def presign_download_url(key) do
    ReqS3.presign_url(
      bucket: bucket(),
      key: key,
      expires: McEmcomm.Storage.download_url_ttl_seconds()
    )
  end

  @impl true
  def get_object(key) do
    url = ReqS3.presign_url(bucket: bucket(), key: key, expires: 60)

    # `decode_body: false` keeps the bytes as uploaded: Req would otherwise
    # decode by content type, and the caller parses the file itself.
    case Req.get(url, decode_body: false) do
      {:ok, %{status: 200, body: body}} -> {:ok, body}
      {:ok, %{status: status}} -> {:error, {:http_status, status}}
      {:error, exception} -> {:error, exception}
    end
  end

  @impl true
  def delete_object(key) do
    url = ReqS3.presign_url(bucket: bucket(), key: key, method: :delete, expires: 60)
    Req.delete!(url)
    :ok
  end

  @impl true
  def copy_object(source_key, destination_key) do
    # S3 CopyObject: a signed PUT on the destination naming the source in
    # `x-amz-copy-source`; metadata (content type) is copied with the bytes.
    %{status: 200} =
      Req.new()
      |> ReqS3.attach()
      |> Req.put!(
        url: "s3://#{bucket()}/#{destination_key}",
        headers: [{"x-amz-copy-source", "/#{bucket()}/#{source_key}"}]
      )

    :ok
  end

  defp bucket, do: Application.fetch_env!(:mc_emcomm, :s3_bucket)
end
