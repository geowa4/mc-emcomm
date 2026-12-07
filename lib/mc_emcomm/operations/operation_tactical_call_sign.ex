defmodule McEmcomm.Operations.OperationTacticalCallSign do
  @moduledoc """
  The tactical call sign planned for a member on an operation (§33). It is
  copied onto the member's check-ins when they join a net assigned to the
  operation.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias McEmcomm.TacticalCallSign

  @type t :: %__MODULE__{}

  schema "operation_tactical_call_signs" do
    field :tactical_call_sign, :string

    belongs_to :operation, McEmcomm.Operations.Operation
    belongs_to :member, McEmcomm.Members.Member

    timestamps(type: :utc_datetime)
  end

  @doc "Only the tactical call sign is cast; the context sets `operation_id` and `member_id`."
  def changeset(assignment, attrs) do
    assignment
    |> cast(attrs, [:tactical_call_sign])
    |> TacticalCallSign.validate()
    |> validate_required([:tactical_call_sign, :operation_id, :member_id])
    |> foreign_key_constraint(:operation_id)
    |> foreign_key_constraint(:member_id)
    |> unique_constraint([:operation_id, :member_id])
    |> unique_constraint(:tactical_call_sign,
      name: :operation_tactical_call_signs_sign_index,
      message: "is already assigned on this operation"
    )
  end
end
