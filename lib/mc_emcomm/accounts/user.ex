defmodule McEmcomm.Accounts.User do
  use Ecto.Schema
  import Ecto.Changeset
  import Ecto.Query, only: [from: 2]

  alias McEmcomm.Accounts.EmailClaim

  @type t :: %__MODULE__{}

  schema "users" do
    field :email, :string
    field :password, :string, virtual: true, redact: true
    field :current_password, :string, virtual: true, redact: true
    field :hashed_password, :string, redact: true
    field :confirmed_at, :utc_datetime
    field :authenticated_at, :utc_datetime, virtual: true
    field :is_admin, :boolean, default: false
    field :totp_secret, :binary, redact: true
    field :totp_confirmed_at, :utc_datetime
    field :totp_last_used_at, :utc_datetime
    field :deactivated_at, :utc_datetime

    belongs_to :merged_into, __MODULE__
    has_many :additional_emails, McEmcomm.Accounts.UserEmail

    timestamps(type: :utc_datetime)
  end

  @doc """
  A user changeset for registering or changing the email.

  It requires the email to change otherwise an error is added.

  ## Options

    * `:validate_unique` - Set to false if you don't want to validate the
      uniqueness of the email, useful when displaying live validations.
      Defaults to `true`.
  """
  def email_changeset(user, attrs, opts \\ []) do
    user
    |> cast(attrs, [:email])
    |> validate_email(opts)
  end

  defp validate_email(changeset, opts) do
    changeset =
      changeset
      |> validate_required([:email])
      |> validate_format(:email, ~r/^[^@,;\s]+@[^@,;\s]+$/,
        message: "must have the @ sign and no spaces"
      )
      |> validate_length(:email, max: 160)

    if Keyword.get(opts, :validate_unique, true) do
      changeset
      |> unsafe_validate_unique(:email, McEmcomm.Repo)
      |> unique_constraint(:email)
      |> validate_not_additional_email()
      |> validate_email_changed()
      |> EmailClaim.claim_email()
    else
      changeset
    end
  end

  # An address somebody holds as an additional one (`users_emails`) is taken
  # just like a primary address is.
  defp validate_not_additional_email(changeset) do
    validate_change(changeset, :email, fn :email, email ->
      if McEmcomm.Repo.exists?(from e in McEmcomm.Accounts.UserEmail, where: e.email == ^email) do
        [email: {"has already been taken", [validation: :unsafe_unique, fields: [:email]]}]
      else
        []
      end
    end)
  end

  defp validate_email_changed(changeset) do
    if get_field(changeset, :email) && get_change(changeset, :email) == nil do
      add_error(changeset, :email, "did not change")
    else
      changeset
    end
  end

  @doc """
  A user changeset for changing the password.

  It is important to validate the length of the password, as long passwords may
  be very expensive to hash for certain algorithms.

  When the account already has a password, `current_password` is required and
  must match it. Accounts that only ever used magic links have nothing to
  check, so they can set a first password without one.

  ## Options

    * `:hash_password` - Hashes the password so it can be stored securely
      in the database and ensures the password field is cleared to prevent
      leaks in the logs. If password hashing is not needed and clearing the
      password field is not desired (like when using this changeset for
      validations on a LiveView form), this option can be set to `false`.
      Defaults to `true`.

    * `:verify_current_password` - Checks `current_password` against the
      stored hash. Set to `false` for live form validation so every
      keystroke does not cost an Argon2 verification; the field is still
      required. Defaults to `true`.
  """
  def password_changeset(user, attrs, opts \\ []) do
    user
    |> cast(attrs, [:password, :current_password])
    |> validate_confirmation(:password, message: "does not match password")
    |> validate_current_password(opts)
    |> validate_password(opts)
  end

  defp validate_current_password(%{data: %{hashed_password: nil}} = changeset, _opts) do
    changeset
  end

  defp validate_current_password(changeset, opts) do
    changeset = validate_required(changeset, [:current_password])
    verify? = Keyword.get(opts, :verify_current_password, true)

    cond do
      Keyword.has_key?(changeset.errors, :current_password) -> changeset
      not verify? -> changeset
      valid_password?(changeset.data, get_change(changeset, :current_password)) -> changeset
      true -> add_error(changeset, :current_password, "is not valid")
    end
  end

  defp validate_password(changeset, opts) do
    changeset
    |> validate_required([:password])
    |> validate_length(:password, min: 12, max: 72)
    # Examples of additional password validation:
    # |> validate_format(:password, ~r/[a-z]/, message: "at least one lower case character")
    # |> validate_format(:password, ~r/[A-Z]/, message: "at least one upper case character")
    # |> validate_format(:password, ~r/[!?@#$%^&*_0-9]/, message: "at least one digit or punctuation character")
    |> maybe_hash_password(opts)
  end

  defp maybe_hash_password(changeset, opts) do
    hash_password? = Keyword.get(opts, :hash_password, true)
    password = get_change(changeset, :password)

    if hash_password? && password && changeset.valid? do
      changeset
      # Hashing could be done with `Ecto.Changeset.prepare_changes/2`, but that
      # would keep the database transaction open longer and hurt performance.
      |> put_change(:hashed_password, Argon2.hash_pwd_salt(password))
      |> delete_change(:password)
      |> delete_change(:current_password)
    else
      changeset
    end
  end

  @doc """
  Confirms the account by setting `confirmed_at`.
  """
  def confirm_changeset(user) do
    now = DateTime.utc_now(:second)
    change(user, confirmed_at: now)
  end

  @doc """
  Grants the admin flag. There is deliberately no `cast/3` path for
  `is_admin`; it is only ever set programmatically (see
  `McEmcomm.Release.promote_admin/1`).
  """
  def admin_changeset(user) do
    change(user, is_admin: true)
  end

  @doc """
  Makes one of the user's additional addresses the primary one. The address
  is already verified and already theirs, so nothing is cast or validated.
  """
  def primary_email_changeset(user, email) when is_binary(email) do
    user
    |> change(email: email)
    |> unique_constraint(:email)
    |> EmailClaim.claim_email()
  end

  @doc """
  Replaces the primary address on an administrator's word
  (`McEmcomm.Members.correct_account/3`). Nobody has shown they can read mail
  at the new address, so the account goes back to unconfirmed, and the
  password goes too: whoever reads mail at the old address may have set it.
  """
  def corrected_email_changeset(user, email) when is_binary(email) do
    user
    |> email_changeset(%{email: email})
    |> change(confirmed_at: nil, hashed_password: nil)
  end

  @doc """
  Shuts the account down after it was merged into `survivor`
  (`McEmcomm.AccountMerge`). The row stays so audit rows keep resolving, but
  nothing can log in to it: the password and admin flag are dropped and the
  primary address, which now belongs to the survivor, is replaced by a
  placeholder under the reserved `.invalid` domain that no mail can reach.
  """
  def deactivate_changeset(user, %__MODULE__{id: survivor_id}) do
    change(user,
      email: "merged-user-#{user.id}@deactivated.invalid",
      hashed_password: nil,
      is_admin: false,
      deactivated_at: DateTime.utc_now(:second),
      merged_into_id: survivor_id
    )
  end

  @doc """
  Turns on TOTP two-factor authentication with the given raw secret.

  `totp_last_used_at` starts at now so the code used to confirm enrollment
  cannot be replayed at the login challenge. There is deliberately no
  `cast/3` path for any TOTP field.
  """
  def totp_enable_changeset(user, secret) when is_binary(secret) do
    now = DateTime.utc_now(:second)
    change(user, totp_secret: secret, totp_confirmed_at: now, totp_last_used_at: now)
  end

  @doc """
  Turns off TOTP two-factor authentication and forgets the secret.
  """
  def totp_disable_changeset(user) do
    change(user, totp_secret: nil, totp_confirmed_at: nil, totp_last_used_at: nil)
  end

  @doc """
  Records a successful TOTP verification so the same code is rejected if
  presented again within its time window.
  """
  def totp_used_changeset(user, %DateTime{} = at) do
    change(user, totp_last_used_at: DateTime.truncate(at, :second))
  end

  @doc """
  Verifies the password.

  If there is no user or the user doesn't have a password, we call
  `Argon2.no_user_verify/0` to avoid timing attacks.
  """
  def valid_password?(%McEmcomm.Accounts.User{hashed_password: hashed_password}, password)
      when is_binary(hashed_password) and byte_size(password) > 0 do
    Argon2.verify_pass(password, hashed_password)
  end

  def valid_password?(_, _) do
    Argon2.no_user_verify()
    false
  end
end
