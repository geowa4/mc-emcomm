defmodule McEmcomm.Repo.Migrations.CreateOperationRoutes do
  use Ecto.Migration

  # Additive (expand) step for GPX routes (SPEC.md §31): a new table only, so
  # code from before this migration is unaffected. A route belongs to the
  # attachment it was read from and goes when that file is deleted.

  def change do
    create table(:operation_routes) do
      add :operation_id, references(:operations, on_delete: :delete_all), null: false

      add :attachment_id, references(:operation_attachments, on_delete: :delete_all), null: false

      add :name, :string, null: false
      add :position, :integer, null: false, default: 0
      add :path, :"geography(MultiLineString,4326)", null: false
      add :length_m, :float, null: false, default: 0.0

      timestamps(type: :utc_datetime)
    end

    create index(:operation_routes, [:operation_id])
    create index(:operation_routes, [:attachment_id])
  end
end
