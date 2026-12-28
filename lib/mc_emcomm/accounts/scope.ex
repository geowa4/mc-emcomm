defmodule McEmcomm.Accounts.Scope do
  @moduledoc """
  Defines the scope of the caller to be used throughout the app.

  The `McEmcomm.Accounts.Scope` allows public interfaces to receive
  information about the caller, such as if the call is initiated from an
  end-user, and if so, which user. Additionally, such a scope can carry fields
  such as "super user" or other privileges for use in authorization checks,
  or to ensure specific code paths can only be accessed for a given scope.

  It is useful for logging as well as for scoping pubsub subscriptions and
  broadcasts when a caller subscribes to an interface or performs a particular
  action.

  Feel free to extend the fields on this struct to fit the needs of
  growing application requirements.
  """

  alias McEmcomm.Accounts.User
  alias McEmcomm.Members
  alias McEmcomm.Members.Member
  alias McEmcomm.Repo

  defstruct user: nil, member: nil, position_admin: false

  @type t :: %__MODULE__{
          user: User.t() | nil,
          member: Member.t() | nil,
          position_admin: boolean()
        }

  @doc """
  Creates a scope for the given user, loading their member profile (if any)
  so `member?/1` and `admin?/1` don't require a separate query at every
  call site.

  Returns nil if no user is given.
  """
  @spec for_user(User.t()) :: t()
  @spec for_user(nil) :: nil
  def for_user(%User{} = user) do
    member = Members.get_member_by_user_id(user.id)
    %__MODULE__{user: user, member: member, position_admin: position_admin?(member)}
  end

  def for_user(nil), do: nil

  @doc """
  Reads the scope's user, member profile, and positions again. A LiveView
  keeps the scope it mounted with for as long as the page stays open, while
  the account may be deactivated or demoted meanwhile. Nil when the account
  is gone or was merged into another.
  """
  @spec refresh(t()) :: t() | nil
  def refresh(%__MODULE__{user: %User{id: id, authenticated_at: authenticated_at}}) do
    case Repo.get(User, id) do
      # `authenticated_at` is virtual: it belongs to the session, not the row.
      %User{deactivated_at: nil} = user -> for_user(%{user | authenticated_at: authenticated_at})
      _gone -> nil
    end
  end

  # Leaving approved status vacates a member's positions, so a non-approved
  # holder shouldn't exist; the approved gate here is defense in depth.
  defp position_admin?(%Member{id: id, status: :approved}), do: Members.holds_admin_position?(id)
  defp position_admin?(_member), do: false

  @doc "True when the scope's user is an approved member."
  @spec approved_member?(t() | nil) :: boolean()
  def approved_member?(%__MODULE__{member: %Member{status: :approved}}), do: true
  def approved_member?(_scope), do: false

  @doc "True when the scope's user is a member still waiting for approval."
  @spec pending_member?(t() | nil) :: boolean()
  def pending_member?(%__MODULE__{member: %Member{status: :pending}}), do: true
  def pending_member?(_scope), do: false

  @doc """
  True when the scope's user may view and edit their own member profile: an
  approved member, or one still waiting for approval (spec §3).
  """
  @spec profile_holder?(t() | nil) :: boolean()
  def profile_holder?(scope), do: approved_member?(scope) or pending_member?(scope)

  @doc """
  True when the scope's user has the admin flag, or is an approved member
  holding a leadership position that grants admin.
  """
  @spec admin?(t() | nil) :: boolean()
  def admin?(%__MODULE__{user: %User{is_admin: true}}), do: true
  def admin?(%__MODULE__{position_admin: true}), do: true
  def admin?(_scope), do: false
end
