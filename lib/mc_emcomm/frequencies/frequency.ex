defmodule McEmcomm.Frequencies.Frequency do
  @moduledoc """
  One row of the ICS 217A worksheet (§35). Frequencies are in MHz, given as a
  member's radio is programmed: receive is the repeater's output.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias McEmcomm.Frequencies.Band

  @type t :: %__MODULE__{}

  @widths ~w(N W)a
  @modes ~w(A D M)a

  # What a radio plan copies from a frequency (§35).
  @channel_fields ~w(channel_name configuration eligible_users rx_frequency rx_width rx_tone
                     tx_frequency tx_width tx_tone mode remarks)a

  @remarks_max_length 200
  @text_max_length 100
  @max_mhz 1_000_000

  schema "frequencies" do
    field :band, Ecto.Enum, values: Band.keys()
    field :channel_name, :string
    field :configuration, :string
    field :eligible_users, :string
    field :rx_frequency, :decimal
    field :rx_width, Ecto.Enum, values: @widths
    field :rx_tone, :string
    field :tx_frequency, :decimal
    field :tx_width, Ecto.Enum, values: @widths
    field :tx_tone, :string
    field :mode, Ecto.Enum, values: @modes, default: :A
    field :remarks, :string

    timestamps(type: :utc_datetime)
  end

  def widths, do: @widths
  def modes, do: @modes
  def channel_fields, do: @channel_fields
  def remarks_max_length, do: @remarks_max_length

  def changeset(frequency, attrs) do
    frequency
    |> cast(attrs, [:band | @channel_fields])
    |> validate_required([:band, :channel_name, :mode])
    |> validate_text_lengths()
    |> validate_mhz(:rx_frequency)
    |> validate_mhz(:tx_frequency)
    |> validate_rx_present()
    |> validate_rx_in_band()
  end

  defp validate_text_lengths(changeset) do
    [:channel_name, :configuration, :eligible_users, :rx_tone, :tx_tone]
    |> Enum.reduce(changeset, &validate_length(&2, &1, max: @text_max_length))
    |> validate_length(:remarks, max: @remarks_max_length)
  end

  # The form shows four decimals. More are refused, not rounded, because a
  # rounded frequency is a different channel.
  defp validate_mhz(changeset, field) do
    changeset
    |> validate_number(field, greater_than: 0, less_than: @max_mhz)
    |> validate_change(field, fn ^field, value ->
      if Decimal.scale(Decimal.normalize(value)) > 4,
        do: [{field, "must have at most four decimals"}],
        else: []
    end)
  end

  # A trunked talkgroup has no frequency of its own.
  defp validate_rx_present(changeset) do
    if get_field(changeset, :band) == :other,
      do: changeset,
      else: validate_required(changeset, [:rx_frequency])
  end

  defp validate_rx_in_band(changeset) do
    band = get_field(changeset, :band)
    rx = get_field(changeset, :rx_frequency)

    with true <- rx != nil and not Keyword.has_key?(changeset.errors, :rx_frequency),
         {low, high} <- Band.range(band),
         true <- Decimal.lt?(rx, low) or Decimal.gt?(rx, high) do
      add_error(changeset, :rx_frequency, "must be from %{low} to %{high} MHz for %{band}",
        low: Decimal.to_string(low),
        high: Decimal.to_string(high),
        band: Band.label(band)
      )
    else
      _in_band_or_unchecked -> changeset
    end
  end
end
