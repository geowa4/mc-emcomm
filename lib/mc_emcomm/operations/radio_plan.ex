defmodule McEmcomm.Operations.RadioPlan do
  @moduledoc "An operation's ICS 205, the Incident Radio Communications Plan (§35). One per operation."

  use Ecto.Schema
  import Ecto.Changeset

  alias McEmcomm.Operations.RadioPlanChannel

  @type t :: %__MODULE__{}

  schema "operation_radio_plans" do
    field :period_from, :utc_datetime
    field :period_to, :utc_datetime
    field :prepared_at, :utc_datetime
    field :prepared_by, :string
    field :special_instructions, :string

    belongs_to :operation, McEmcomm.Operations.Operation

    has_many :channels, RadioPlanChannel, preload_order: [asc: :position, asc: :id]

    timestamps(type: :utc_datetime)
  end

  @doc "The context sets `operation_id`."
  def changeset(plan, attrs) do
    plan
    |> cast(attrs, [:period_from, :period_to, :prepared_at, :prepared_by, :special_instructions])
    |> validate_required([:period_from, :period_to])
    |> validate_length(:prepared_by, max: 100)
    |> validate_length(:special_instructions, max: 2000)
    |> validate_period()
    |> foreign_key_constraint(:operation_id)
  end

  defp validate_period(changeset) do
    from = get_field(changeset, :period_from)
    to = get_field(changeset, :period_to)

    if from && to && DateTime.compare(to, from) != :gt,
      do: add_error(changeset, :period_to, "must be after the start of the period"),
      else: changeset
  end
end
