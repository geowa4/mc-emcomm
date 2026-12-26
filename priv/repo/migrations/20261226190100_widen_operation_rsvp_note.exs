defmodule McEmcomm.Repo.Migrations.WidenOperationRsvpNote do
  use Ecto.Migration

  # `note` was varchar(255) while the changeset allows 500 characters (#68).
  # `text` rather than varchar(500): the changeset counts graphemes and Postgres
  # counts code points, so a 500-character note can be longer than that here.
  #
  # The old release tolerates it: it reads and writes the column as a string
  # either way. Postgres does not rewrite the table for varchar -> text, so the
  # lock is brief. No later deploy has anything left to do.
  def up do
    execute "SET LOCAL lock_timeout = '5s'"

    alter table(:operation_rsvps) do
      # Widening only: nothing the running release does stops working.
      # credo:disable-for-next-line McEmcomm.Credo.SafeMigration
      modify :note, :text, from: :string
    end
  end

  # Fails, rather than truncating, once a note longer than 255 exists.
  def down do
    execute "SET LOCAL lock_timeout = '5s'"

    alter table(:operation_rsvps) do
      modify :note, :string, from: :text
    end
  end
end
