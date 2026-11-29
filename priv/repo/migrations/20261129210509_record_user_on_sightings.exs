defmodule McEmcomm.Repo.Migrations.RecordUserOnSightings do
  use Ecto.Migration

  # The sighting page moved behind login (SPEC.md §9), so each row records
  # the account that scanned the code. `user_id` stays nullable: rows written
  # before this change have no user, and deleting an account keeps its
  # sightings.
  #
  # User-agent parsing was removed with the ua_inspector dependency, so the
  # five columns it filled go too. Adding a column and dropping others in one
  # release is not expand-contract (CONTRIBUTING.md § Database & migrations):
  # instances of the previous release fail to write sightings until the
  # rollout finishes. That was accepted because only the dev site existed
  # when this shipped; do not copy the pattern once there is a production
  # database.

  def change do
    alter table(:sightings) do
      add :user_id, references(:users, on_delete: :nilify_all)

      remove :browser_name, :string
      remove :browser_version, :string
      remove :os_name, :string
      remove :os_version, :string
      remove :device_type, :string
    end
  end
end
