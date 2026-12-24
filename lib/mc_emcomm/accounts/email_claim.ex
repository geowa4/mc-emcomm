defmodule McEmcomm.Accounts.EmailClaim do
  @moduledoc """
  Keeps an address on one account (SPEC.md §29).

  A primary address lives in `users` and an additional one in `users_emails`.
  Each table has a unique index, but nothing in the database spans the two,
  so two requests could each find an address free and store it in a different
  table. Whoever stores an address therefore takes a lock on that address
  first and looks at the other table while holding it.
  """

  import Ecto.Changeset
  import Ecto.Query

  alias McEmcomm.Accounts.{User, UserEmail}

  @doc """
  Refuses the changeset's new email, as already taken, when another account
  holds it in the other table. Runs inside the transaction of the insert or
  update, whose end releases the lock.
  """
  @spec claim_email(Ecto.Changeset.t()) :: Ecto.Changeset.t()
  def claim_email(%Ecto.Changeset{} = changeset) do
    prepare_changes(changeset, fn changeset ->
      case fetch_change(changeset, :email) do
        {:ok, email} -> check_other_table(changeset, email)
        :error -> changeset
      end
    end)
  end

  defp check_other_table(%{repo: repo, data: data} = changeset, email) do
    repo.query!("SELECT pg_advisory_xact_lock(hashtextextended(lower($1), 0))", [email])

    {holders, account_id} = holders(data, email)

    if Enum.all?(repo.all(holders), &(&1 == account_id)),
      do: changeset,
      else: add_error(changeset, :email, "has already been taken")
  end

  defp holders(%User{id: id}, email),
    do: {from(e in UserEmail, where: e.email == ^email, select: e.user_id), id}

  defp holders(%UserEmail{user_id: user_id}, email),
    do: {from(u in User, where: u.email == ^email, select: u.id), user_id}
end
