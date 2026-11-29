defmodule McEmcomm.Repo.Migrations.IndexSightingsUserId do
  use Ecto.Migration

  # Backs the `sightings.user_id` foreign key (nilify on account deletion,
  # re-pointing on account merge). Built concurrently, outside a transaction
  # and without the migration lock (CONTRIBUTING.md § Database & migrations).

  @disable_ddl_transaction true
  @disable_migration_lock true

  def change do
    create index(:sightings, [:user_id], concurrently: true)
  end
end
