defmodule McEmcomm.Repo.Migrations.CreateFrequenciesAndRadioPlans do
  use Ecto.Migration

  # New tables, which the old release never reads or writes. No later deploy
  # has anything left to do.
  def change do
    execute "SET LOCAL lock_timeout = '5s'", "SET LOCAL lock_timeout = '5s'"

    create table(:frequencies) do
      add :band, :string, null: false
      channel_columns()

      timestamps(type: :utc_datetime)
    end

    create table(:operation_radio_plans) do
      add :operation_id, references(:operations, on_delete: :delete_all), null: false
      add :period_from, :utc_datetime, null: false
      add :period_to, :utc_datetime, null: false
      add :prepared_at, :utc_datetime
      add :prepared_by, :string
      add :special_instructions, :text

      timestamps(type: :utc_datetime)
    end

    create unique_index(:operation_radio_plans, [:operation_id])

    create table(:operation_radio_plan_channels) do
      add :radio_plan_id, references(:operation_radio_plans, on_delete: :delete_all), null: false
      add :frequency_id, references(:frequencies, on_delete: :nilify_all)
      add :position, :integer, null: false
      add :zone_group, :string
      add :channel_number, :string
      add :function, :string
      add :assignment, :string
      channel_columns()

      timestamps(type: :utc_datetime)
    end

    create unique_index(:operation_radio_plan_channels, [:radio_plan_id, :frequency_id])
    create index(:operation_radio_plan_channels, [:frequency_id])
  end

  defp channel_columns do
    add :channel_name, :string, null: false
    add :configuration, :string
    add :eligible_users, :string
    add :rx_frequency, :decimal, precision: 12, scale: 4
    add :rx_width, :string
    add :rx_tone, :string
    add :tx_frequency, :decimal, precision: 12, scale: 4
    add :tx_width, :string
    add :tx_tone, :string
    add :mode, :string, null: false
    add :remarks, :string
  end
end
