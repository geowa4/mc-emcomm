defmodule McEmcomm.Repo.Migrations.CreateUsersTwoFactorThrottles do
  use Ecto.Migration

  # A new table, which the old release never reads or writes. No later deploy
  # has anything left to do.
  def change do
    execute "SET LOCAL lock_timeout = '5s'", "SET LOCAL lock_timeout = '5s'"

    create table(:users_two_factor_throttles) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :primary_factor, :string, null: false
      add :failures, :integer, null: false, default: 0
      add :locked_until, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create unique_index(:users_two_factor_throttles, [:user_id, :primary_factor])
  end
end
