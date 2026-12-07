defmodule McEmcomm.Members.MemberNotifier do
  @moduledoc """
  Delivers membership emails (new-member notices to designated position
  holders, approval notices and invitations to the member) through
  `McEmcomm.Mailer`.

  This module is called from inside the `McEmcomm.Accounts` context, where no
  web caller can hand in a URL builder, so it resolves the admin link itself
  through verified routes.
  """
  use McEmcommWeb, :verified_routes

  import Swoosh.Email

  alias McEmcomm.Accounts.User
  alias McEmcomm.Mailer
  alias McEmcomm.Members.Member

  @doc """
  Sends one plain-text "new member awaiting approval" email to each recipient
  about `member` (whose account is `user`). Recipients each get their own
  message so holders' addresses are not exposed to one another. A failed
  delivery does not stop the rest; the failures come back as
  `{recipient_user_id, reason}`.
  """
  @spec deliver_new_member_notice(Member.t(), User.t(), [User.t()]) ::
          {:ok, [Swoosh.Email.t()]} | {:error, [{integer() | nil, term()}]}
  def deliver_new_member_notice(%Member{} = member, %User{} = user, recipients) do
    subject = "New member awaiting approval: #{member.name}"
    body = new_member_body(member, user)

    results = Enum.map(recipients, &{&1.id, deliver(&1.email, subject, body)})

    case for {id, {:error, reason}} <- results, do: {id, reason} do
      [] -> {:ok, for({_id, {:ok, email}} <- results, do: email)}
      failures -> {:error, failures}
    end
  end

  @doc """
  Tells `user` that the membership profile `member` has been approved and
  where to log in.
  """
  @spec deliver_membership_approved(Member.t(), User.t()) ::
          {:ok, Swoosh.Email.t()} | {:error, term()}
  def deliver_membership_approved(%Member{} = member, %User{} = user) do
    deliver(user.email, "Your Monroe County ARES/RACES membership is approved", """

    ==============================

    Hi #{member.name},

    Your membership in Monroe County ARES/RACES has been approved. Welcome
    aboard.

    Log in to the member portal to complete your profile, see upcoming
    operations, and check into nets:

    #{url(~p"/users/log-in")}

    ==============================
    """)
  end

  @doc """
  Tells `user` that an administrator has invited them and that the profile
  `member` is already approved. The message carries no login token: login
  links expire within minutes, so the invitee requests a fresh one from the
  login page whenever they get to it.
  """
  @spec deliver_invitation(Member.t(), User.t()) :: {:ok, Swoosh.Email.t()} | {:error, term()}
  def deliver_invitation(%Member{} = member, %User{} = user) do
    deliver(user.email, "You're invited to Monroe County ARES/RACES", """

    ==============================

    Hi #{member.name},

    You have been invited to join the Monroe County ARES/RACES member
    portal. Your membership is already approved.

    To get started, open the page below and enter this email address
    (#{user.email}). We will send you a link to confirm your account and
    log in:

    #{url(~p"/users/log-in")}

    Once you are in, complete your profile, see upcoming operations, and
    check into nets.

    If you were not expecting this invitation, please ignore this email.

    ==============================
    """)
  end

  defp new_member_body(member, user) do
    """

    ==============================

    A new member has registered and is waiting for approval. They have not
    confirmed their email address yet.

    Name:      #{member.name}
    Call sign: #{member.call_sign || "none given"}
    Email:     #{user.email}

    Review pending members here:

    #{url(~p"/admin/members")}

    You are receiving this because you hold a leadership position configured
    to be notified when a new member joins.

    ==============================
    """
  end

  # Delivers the email using the application mailer.
  defp deliver(recipient, subject, body) do
    email =
      new()
      |> to(recipient)
      |> from({"Monroe County ARES/RACES", Application.fetch_env!(:mc_emcomm, :mail_from)})
      |> subject(subject)
      |> text_body(body)

    with {:ok, _metadata} <- Mailer.deliver(email) do
      {:ok, email}
    end
  end
end
