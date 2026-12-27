defmodule McEmcomm.Accounts.TwoFactorThrottle do
  @moduledoc """
  Counts an account's wrong authenticator codes and says when it may try again.

  There is one row per primary factor, so somebody who knows only a member's
  password can lock the logins that start with that password but not the ones
  that start with an emailed link. Recovery codes are not counted: they are
  80-bit random values, and they are the way in while a lock lasts.

  Read and write a row only while holding the lock on its user's row, as
  `McEmcomm.Accounts.verify_totp/3` does.
  """
  use Ecto.Schema

  alias McEmcomm.Accounts.User

  @type primary_factor :: :password | :magic_link
  @type t :: %__MODULE__{}

  @max_failures 5
  @first_lock_in_seconds 15 * 60
  @longest_lock_in_seconds 24 * 60 * 60

  schema "users_two_factor_throttles" do
    field :primary_factor, Ecto.Enum, values: [:password, :magic_link]
    field :failures, :integer, default: 0
    field :locked_until, :utc_datetime
    belongs_to :user, User

    timestamps(type: :utc_datetime)
  end

  @doc "How many wrong codes in a row lock the login method."
  @spec max_failures() :: pos_integer()
  def max_failures, do: @max_failures

  @doc "Whether codes are refused at `now`."
  @spec locked?(t(), DateTime.t()) :: boolean()
  def locked?(%__MODULE__{locked_until: nil}, _now), do: false
  def locked?(%__MODULE__{locked_until: until}, now), do: DateTime.after?(until, now)

  @doc """
  Counts one more wrong code. From the fifth on, each one locks the login
  method, for 15 minutes at first and twice as long each time, up to a day.
  """
  @spec failure_changeset(t(), DateTime.t()) :: Ecto.Changeset.t()
  def failure_changeset(%__MODULE__{} = throttle, now) do
    failures = throttle.failures + 1
    Ecto.Changeset.change(throttle, failures: failures, locked_until: lock_end(failures, now))
  end

  defp lock_end(failures, _now) when failures < @max_failures, do: nil

  defp lock_end(failures, now) do
    # Capped before doubling as well, so a long streak cannot build a huge number.
    doublings = min(failures - @max_failures, 10)
    seconds = min(@first_lock_in_seconds * 2 ** doublings, @longest_lock_in_seconds)
    DateTime.add(now, seconds, :second)
  end
end
