defmodule McEmcomm.Repo.Migrations.DropFlyRegionFromSightings do
  use Ecto.Migration

  # Contract step. `sightings.fly_region` held the Fly-Region header from the
  # removed Fly.io deployment. The previous commit stopped reading and writing
  # it, so this migration must ship in a later deploy than that code: once no
  # running release references the column, dropping it is safe. Dropping a
  # column is a catalog-only change; the short lock_timeout keeps it from
  # queueing behind a long transaction on the hot sightings table.

  def up do
    execute "SET LOCAL lock_timeout = '5s'"

    alter table(:sightings) do
      remove :fly_region
    end
  end

  def down do
    alter table(:sightings) do
      add :fly_region, :string
    end
  end
end
