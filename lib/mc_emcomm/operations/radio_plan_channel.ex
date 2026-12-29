defmodule McEmcomm.Operations.RadioPlanChannel do
  @moduledoc """
  A channel on an operation's ICS 205 (§35). The channel's details are a copy
  of the frequency as it was when it was added. `frequency_id` only tells which
  frequencies are already on the plan, and is forgotten when one is deleted.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias McEmcomm.Frequencies.Frequency

  @type t :: %__MODULE__{}

  schema "operation_radio_plan_channels" do
    field :position, :integer
    field :zone_group, :string
    field :channel_number, :string
    field :function, :string
    field :assignment, :string

    field :channel_name, :string
    field :configuration, :string
    field :eligible_users, :string
    field :rx_frequency, :decimal
    field :rx_width, Ecto.Enum, values: Frequency.widths()
    field :rx_tone, :string
    field :tx_frequency, :decimal
    field :tx_width, Ecto.Enum, values: Frequency.widths()
    field :tx_tone, :string
    field :mode, Ecto.Enum, values: Frequency.modes()
    field :remarks, :string

    belongs_to :radio_plan, McEmcomm.Operations.RadioPlan
    belongs_to :frequency, Frequency

    timestamps(type: :utc_datetime)
  end

  @doc "Casts what is decided for the operation; the context copies the rest from a frequency."
  def changeset(channel, attrs) do
    channel
    |> cast(attrs, [:zone_group, :channel_number, :function, :assignment, :remarks])
    |> validate_length(:zone_group, max: 20)
    |> validate_length(:channel_number, max: 20)
    |> validate_length(:function, max: 100)
    |> validate_length(:assignment, max: 100)
    |> validate_length(:remarks, max: Frequency.remarks_max_length())
  end
end
