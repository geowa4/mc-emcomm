defmodule McEmcomm.StateRaceTest do
  @moduledoc """
  States that must stay impossible when two requests arrive together.
  """
  use McEmcomm.RaceCase, async: false
  use McEmcommWeb, :verified_routes

  import McEmcomm.AccountsFixtures
  import McEmcomm.McEmcommFixtures
  import McEmcommWeb.ConnCase, only: [put_pending_two_factor: 2]
  import Phoenix.ConnTest

  alias McEmcomm.Accounts
  alias McEmcomm.Accounts.{TwoFactorThrottle, User, UserEmail, UserToken}
  alias McEmcomm.Members
  alias McEmcomm.Members.MemberPosition
  alias McEmcomm.Net
  alias McEmcomm.Net.{NetCheckin, NetSession}
  alias McEmcomm.OAuth.{Token, Tokens}
  alias McEmcomm.OAuthFixtures

  @endpoint McEmcommWeb.Endpoint

  describe "nets" do
    setup do
      %{session: net_session_fixture(member_fixture(%{call_sign: "W2NCO"}))}
    end

    # SPEC §14: ending a net ends every open check-in, and an ended net
    # refuses new ones.
    test "no check-in is left open on an ended net", %{session: session} do
      race(
        ~r/"net_sessions"/,
        fn -> Net.check_in(session, %{"call_sign" => "W2RACE"}) end,
        fn -> Net.end_session(session) end
      )

      assert Repo.get!(NetSession, session.id).ended_at

      assert [] ==
               Repo.all(
                 from c in NetCheckin,
                   where: c.net_session_id == ^session.id and is_nil(c.ended_at),
                   select: c.call_sign
               )
    end

    # SPEC §14: a second end is refused with {:error, :ended}.
    test "a net ends once", %{session: session} do
      end_net = fn -> session |> Net.end_session() |> elem(0) end

      {first, second} = race(~r/"net_sessions"/, end_net, end_net)

      assert Enum.sort([first, second]) == [:error, :ok]
    end

    # SPEC §33: a tactical call sign names one station on the air at a time.
    test "one station holds a tactical call sign", %{session: session} do
      check_in = fn call_sign ->
        Net.check_in(session, %{"call_sign" => call_sign, "tactical_call_sign" => "SAG1"})
      end

      race(~r/"net_checkins"/, fn -> check_in.("W2AAA") end, fn -> check_in.("W2BBB") end)

      assert [_one_station] =
               Repo.all(
                 from c in NetCheckin,
                   where: c.net_session_id == ^session.id and is_nil(c.ended_at),
                   where: c.tactical_call_sign == "SAG1",
                   select: c.call_sign
               )
    end
  end

  # SPEC §4: only approved members hold positions, and position-derived admin
  # access ends with the status.
  test "a member deactivated during an assignment holds no position" do
    %{user: admin} = admin_scope_fixture()
    member = member_fixture()
    position = position_fixture(%{grants_admin: true})

    race(
      ~r/"member_positions"/,
      fn -> Members.assign_position(Members.get_member!(member.id), position) end,
      fn ->
        {:ok, _} =
          Members.transition_status(Members.get_member!(member.id), :inactive, admin, "Left")
      end
    )

    assert Members.get_member!(member.id).status == :inactive
    refute Repo.exists?(from mp in MemberPosition, where: mp.member_id == ^member.id)
  end

  # SPEC §29: an address belongs to one account, as its primary address or an
  # additional one.
  test "an address belongs to one account" do
    user = user_fixture()
    address = unique_user_email()
    token = email_claim_token(user, address)

    race(
      ~r/"users_emails"/,
      fn -> Accounts.confirm_additional_email(user, token) end,
      fn -> Accounts.register_user(%{email: address}) end
    )

    primary = Repo.all(from u in User, where: u.email == ^address, select: u.id)
    additional = Repo.all(from e in UserEmail, where: e.email == ^address, select: e.user_id)

    assert [_one_account] = primary ++ additional
  end

  # SPEC §9.3: every wrong code counts, so guessing in parallel gains nothing.
  test "wrong authenticator codes that arrive together are both counted" do
    %{user: user} = user_with_totp_fixture()
    guess = fn -> Accounts.verify_totp(user, "000000", :password) end

    race(~r/"users"/, guess, guess)

    assert Repo.get_by!(TwoFactorThrottle, user_id: user.id).failures == 2
  end

  # `Accounts.verify_totp/3`: "A code is accepted at most once."
  test "an authenticator code opens one session" do
    %{user: user, secret: secret} = user_with_totp_fixture()
    code = totp_code(secret)

    log_in = fn ->
      build_conn()
      |> put_pending_two_factor(user)
      |> post(~p"/users/two-factor", %{"user" => %{"code" => code}})
      |> Plug.Conn.get_session(:user_token)
    end

    race(~r/"users"/, log_in, log_in)

    sessions = from t in UserToken, where: t.user_id == ^user.id and t.context == "session"
    assert Repo.aggregate(sessions, :count) == 1
  end

  describe "OAuth refresh (SPEC §24: rotated on use, family revoked on reuse)" do
    setup do
      %{user: member_fixture().user, client: OAuthFixtures.public_client_fixture()}
    end

    defp live_tokens(user) do
      Repo.all(from t in Token, where: t.user_id == ^user.id and is_nil(t.revoked_at))
    end

    test "a token refreshed twice at once is answered as reuse", %{user: user, client: client} do
      issued = OAuthFixtures.tokens_fixture(user, client_id: client.client_id)

      refresh = fn ->
        conn =
          post(build_conn(), ~p"/oauth/token", %{
            "grant_type" => "refresh_token",
            "refresh_token" => issued.refresh_token,
            "client_id" => client.client_id
          })

        conn.status
      end

      {first, second} = race(~r/"oauth_tokens"/, refresh, refresh)

      assert Enum.sort([first, second]) == [200, 400]
      assert live_tokens(user) == []
    end

    test "revoking a family revokes the pair being issued in it", %{user: user, client: client} do
      stolen = OAuthFixtures.tokens_fixture(user, client_id: client.client_id)
      {:ok, current} = Tokens.refresh(stolen.refresh_token, client.client_id)

      # The client rotates its token while somebody replays the one before it.
      {_rotated, replayed} =
        race(
          ~r/^UPDATE "oauth_tokens"/,
          fn -> Tokens.refresh(current.refresh_token, client.client_id) end,
          fn -> Tokens.refresh(stolen.refresh_token, client.client_id) end
        )

      assert replayed == {:error, :invalid_grant}
      assert live_tokens(user) == []
    end
  end
end
