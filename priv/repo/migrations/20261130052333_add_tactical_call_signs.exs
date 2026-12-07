defmodule McEmcomm.Repo.Migrations.AddTacticalCallSigns do
  use Ecto.Migration

  # Expand step for tactical call signs (SPEC.md §7.17, §7.31, §33). The
  # nullable `net_checkins` column is a catalog-only change that the old code
  # never reads, and it gets no index: it is only ever looked up within one
  # net, which `net_session_id` already narrows. The plan table is brand new,
  # so nothing reads it during the blue-green rollout and its indexes can be
  # built inside the transaction (CONTRIBUTING.md § Database & migrations).
  # There is no contract step for this feature.

  def change do
    alter table(:net_checkins) do
      add :tactical_call_sign, :citext
    end

    create table(:operation_tactical_call_signs) do
      add :operation_id, references(:operations, on_delete: :delete_all), null: false
      add :member_id, references(:members, on_delete: :delete_all), null: false
      add :tactical_call_sign, :citext, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:operation_tactical_call_signs, [:operation_id, :member_id])

    create unique_index(:operation_tactical_call_signs, [:operation_id, :tactical_call_sign],
             name: :operation_tactical_call_signs_sign_index
           )

    create index(:operation_tactical_call_signs, [:member_id])
  end
end
