defmodule McEmcomm.Operations.OperationRoute do
  @moduledoc """
  A line drawn on an operation's map, read from a GPX attachment (§31): one
  per `trk` or `rte` in the file. `path` is a `MultiLineString` (a track's
  segments stay separate lines), simplified on import; `length_m` is the
  length of the line as uploaded, in meters.

  Routes are only ever built by `McEmcomm.Operations.import_gpx/1` and
  `copy_operation/3`, so nothing is cast from user input.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}

  @name_max_length 255
  def name_max_length, do: @name_max_length

  schema "operation_routes" do
    field :name, :string
    field :position, :integer, default: 0
    field :path, Geo.PostGIS.Geometry
    field :length_m, :float, default: 0.0

    belongs_to :operation, McEmcomm.Operations.Operation
    belongs_to :attachment, McEmcomm.Operations.OperationAttachment

    timestamps(type: :utc_datetime)
  end

  def changeset(route) do
    route
    |> change()
    |> validate_required([:operation_id, :attachment_id, :name, :path])
    |> validate_length(:name, max: @name_max_length)
    |> foreign_key_constraint(:operation_id)
    |> foreign_key_constraint(:attachment_id)
  end
end
