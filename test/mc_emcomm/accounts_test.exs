defmodule McEmcomm.AccountsTest do
  use McEmcomm.DataCase, async: true

  alias McEmcomm.Accounts

  import McEmcomm.AccountsFixtures
  alias McEmcomm.Accounts.{RecoveryCode, TwoFactorThrottle, User, UserToken}
  alias McEmcomm.McEmcommFixtures
  alias McEmcomm.Members

  describe "get_user_by_email/1" do
    test "does not return the user if the email does not exist" do
      refute Accounts.get_user_by_email("unknown@example.com")
    end

    test "returns the user if the email exists" do
      %{id: id} = user = user_fixture()
      assert %User{id: ^id} = Accounts.get_user_by_email(user.email)
    end
  end

  describe "promote_to_admin/1" do
    test "sets the admin flag" do
      user = user_fixture()
      refute user.is_admin

      assert {:ok, %User{is_admin: true}} = Accounts.promote_to_admin(user)
      assert Accounts.get_user!(user.id).is_admin
    end

    test "is idempotent for an existing admin" do
      {:ok, admin} = user_fixture() |> Accounts.promote_to_admin()
      assert {:ok, %User{is_admin: true}} = Accounts.promote_to_admin(admin)
    end
  end

  describe "get_user_by_email_and_password/2" do
    test "does not return the user if the email does not exist" do
      refute Accounts.get_user_by_email_and_password("unknown@example.com", "hello world!")
    end

    test "does not return the user if the password is not valid" do
      user = user_fixture() |> set_password()
      refute Accounts.get_user_by_email_and_password(user.email, "invalid")
    end

    test "returns the user if the email and password are valid" do
      %{id: id} = user = user_fixture() |> set_password()

      assert %User{id: ^id} =
               Accounts.get_user_by_email_and_password(user.email, valid_user_password())
    end
  end

  describe "get_user!/1" do
    test "raises if id is invalid" do
      assert_raise Ecto.NoResultsError, fn ->
        Accounts.get_user!(-1)
      end
    end

    test "returns the user with the given id" do
      %{id: id} = user = user_fixture()
      assert %User{id: ^id} = Accounts.get_user!(user.id)
    end
  end

  describe "register_user/1" do
    test "requires email to be set" do
      {:error, changeset} = Accounts.register_user(%{})

      assert %{email: ["can't be blank"]} = errors_on(changeset)
    end

    test "validates email when given" do
      {:error, changeset} = Accounts.register_user(%{email: "not valid"})

      assert %{email: ["must have the @ sign and no spaces"]} = errors_on(changeset)
    end

    test "validates maximum values for email for security" do
      too_long = String.duplicate("db", 100)
      {:error, changeset} = Accounts.register_user(%{email: too_long})
      assert "should be at most 160 character(s)" in errors_on(changeset).email
    end

    test "validates email uniqueness" do
      %{email: email} = user_fixture()
      {:error, changeset} = Accounts.register_user(%{email: email})
      assert "has already been taken" in errors_on(changeset).email

      # Now try with the uppercased email too, to check that email case is ignored.
      {:error, changeset} = Accounts.register_user(%{email: String.upcase(email)})
      assert "has already been taken" in errors_on(changeset).email
    end

    test "registers users without password" do
      email = unique_user_email()
      {:ok, user} = Accounts.register_user(valid_user_attributes(email: email))
      assert user.email == email
      assert is_nil(user.hashed_password)
      assert is_nil(user.confirmed_at)
      assert is_nil(user.password)
    end
  end

  describe "sudo_mode?/2" do
    test "validates the authenticated_at time" do
      now = DateTime.utc_now()

      assert Accounts.sudo_mode?(%User{authenticated_at: DateTime.utc_now()})
      assert Accounts.sudo_mode?(%User{authenticated_at: DateTime.add(now, -19, :minute)})
      refute Accounts.sudo_mode?(%User{authenticated_at: DateTime.add(now, -21, :minute)})

      # minute override
      refute Accounts.sudo_mode?(
               %User{authenticated_at: DateTime.add(now, -11, :minute)},
               -10
             )

      # not authenticated
      refute Accounts.sudo_mode?(%User{})
    end
  end

  describe "change_user_email/3" do
    test "returns a user changeset" do
      assert %Ecto.Changeset{} = changeset = Accounts.change_user_email(%User{})
      assert changeset.required == [:email]
    end
  end

  describe "deliver_user_update_email_instructions/3" do
    setup do
      %{user: user_fixture()}
    end

    test "sends token through notification", %{user: user} do
      token =
        extract_user_token(fn url ->
          Accounts.deliver_user_update_email_instructions(user, "current@example.com", url)
        end)

      {:ok, token} = Base.url_decode64(token, padding: false)
      assert user_token = Repo.get_by(UserToken, token: :crypto.hash(:sha256, token))
      assert user_token.user_id == user.id
      assert user_token.sent_to == user.email
      assert user_token.context == "change:current@example.com"
    end
  end

  describe "update_user_email/2" do
    setup do
      user = unconfirmed_user_fixture()
      email = unique_user_email()

      token =
        extract_user_token(fn url ->
          Accounts.deliver_user_update_email_instructions(%{user | email: email}, user.email, url)
        end)

      %{user: user, token: token, email: email}
    end

    test "updates the email with a valid token", %{user: user, token: token, email: email} do
      assert {:ok, %{email: ^email}} = Accounts.update_user_email(user, token)
      changed_user = Repo.get!(User, user.id)
      assert changed_user.email != user.email
      assert changed_user.email == email
      refute Repo.get_by(UserToken, user_id: user.id)
    end

    test "does not update email with invalid token", %{user: user} do
      assert Accounts.update_user_email(user, "oops") ==
               {:error, :transaction_aborted}

      assert Repo.get!(User, user.id).email == user.email
      assert Repo.get_by(UserToken, user_id: user.id)
    end

    test "does not update email if user email changed", %{user: user, token: token} do
      assert Accounts.update_user_email(%{user | email: "current@example.com"}, token) ==
               {:error, :transaction_aborted}

      assert Repo.get!(User, user.id).email == user.email
      assert Repo.get_by(UserToken, user_id: user.id)
    end

    test "does not update email if token expired", %{user: user, token: token} do
      {1, nil} = Repo.update_all(UserToken, set: [inserted_at: ~N[2020-01-01 00:00:00]])

      assert Accounts.update_user_email(user, token) ==
               {:error, :transaction_aborted}

      assert Repo.get!(User, user.id).email == user.email
      assert Repo.get_by(UserToken, user_id: user.id)
    end
  end

  describe "change_user_password/3" do
    test "returns a user changeset" do
      assert %Ecto.Changeset{} = changeset = Accounts.change_user_password(%User{})
      assert changeset.required == [:password]
    end

    test "allows fields to be set" do
      changeset =
        Accounts.change_user_password(
          %User{},
          %{
            "password" => "new valid password"
          },
          hash_password: false
        )

      assert changeset.valid?
      assert get_change(changeset, :password) == "new valid password"
      assert is_nil(get_change(changeset, :hashed_password))
    end
  end

  describe "update_user_password/2" do
    setup do
      %{user: user_fixture()}
    end

    test "validates password", %{user: user} do
      {:error, changeset} =
        Accounts.update_user_password(user, %{
          password: "not valid",
          password_confirmation: "another"
        })

      assert %{
               password: ["should be at least 12 character(s)"],
               password_confirmation: ["does not match password"]
             } = errors_on(changeset)
    end

    test "validates maximum values for password for security", %{user: user} do
      too_long = String.duplicate("db", 100)

      {:error, changeset} =
        Accounts.update_user_password(user, %{password: too_long})

      assert "should be at most 72 character(s)" in errors_on(changeset).password
    end

    test "updates the password", %{user: user} do
      {:ok, {user, expired_tokens}} =
        Accounts.update_user_password(user, %{
          password: "new valid password"
        })

      assert expired_tokens == []
      assert is_nil(user.password)
      assert Accounts.get_user_by_email_and_password(user.email, "new valid password")
    end

    test "requires the current password once one is set", %{user: user} do
      user = set_password(user)

      {:error, changeset} =
        Accounts.update_user_password(user, %{password: "new valid password"})

      assert %{current_password: ["can't be blank"]} = errors_on(changeset)

      {:error, changeset} =
        Accounts.update_user_password(user, %{
          current_password: "wrong password",
          password: "new valid password"
        })

      assert %{current_password: ["is not valid"]} = errors_on(changeset)
      refute Accounts.get_user_by_email_and_password(user.email, "new valid password")
    end

    test "changes the password when the current one matches", %{user: user} do
      user = set_password(user)

      {:ok, {user, _expired_tokens}} =
        Accounts.update_user_password(user, %{
          current_password: valid_user_password(),
          password: "new valid password"
        })

      assert is_nil(user.current_password)
      assert Accounts.get_user_by_email_and_password(user.email, "new valid password")
    end

    test "deletes all tokens for the given user", %{user: user} do
      _ = Accounts.generate_user_session_token(user)

      {:ok, {_, _}} =
        Accounts.update_user_password(user, %{
          password: "new valid password"
        })

      refute Repo.get_by(UserToken, user_id: user.id)
    end
  end

  describe "generate_user_session_token/1" do
    setup do
      %{user: user_fixture()}
    end

    test "generates a token", %{user: user} do
      token = Accounts.generate_user_session_token(user)
      assert user_token = Repo.get_by(UserToken, token: token)
      assert user_token.context == "session"
      assert user_token.authenticated_at != nil

      # Creating the same token for another user should fail
      assert_raise Ecto.ConstraintError, fn ->
        Repo.insert!(%UserToken{
          token: user_token.token,
          user_id: user_fixture().id,
          context: "session"
        })
      end
    end

    test "duplicates the authenticated_at of given user in new token", %{user: user} do
      user = %{user | authenticated_at: DateTime.add(DateTime.utc_now(:second), -3600)}
      token = Accounts.generate_user_session_token(user)
      assert user_token = Repo.get_by(UserToken, token: token)
      assert user_token.authenticated_at == user.authenticated_at
      assert DateTime.compare(user_token.inserted_at, user.authenticated_at) == :gt
    end
  end

  describe "get_user_by_session_token/1" do
    setup do
      user = user_fixture()
      token = Accounts.generate_user_session_token(user)
      %{user: user, token: token}
    end

    test "returns user by token", %{user: user, token: token} do
      assert {session_user, token_inserted_at} = Accounts.get_user_by_session_token(token)
      assert session_user.id == user.id
      assert session_user.authenticated_at != nil
      assert token_inserted_at != nil
    end

    test "does not return user for invalid token" do
      refute Accounts.get_user_by_session_token("oops")
    end

    test "does not return user for expired token", %{token: token} do
      dt = ~N[2020-01-01 00:00:00]
      {1, nil} = Repo.update_all(UserToken, set: [inserted_at: dt, authenticated_at: dt])
      refute Accounts.get_user_by_session_token(token)
    end
  end

  describe "get_user_by_magic_link_token/1" do
    setup do
      user = user_fixture()
      {encoded_token, _hashed_token} = generate_user_magic_link_token(user)
      %{user: user, token: encoded_token}
    end

    test "returns user by token", %{user: user, token: token} do
      assert session_user = Accounts.get_user_by_magic_link_token(token)
      assert session_user.id == user.id
    end

    test "does not return user for invalid token" do
      refute Accounts.get_user_by_magic_link_token("oops")
    end

    test "does not return user for expired token", %{token: token} do
      {1, nil} = Repo.update_all(UserToken, set: [inserted_at: ~N[2020-01-01 00:00:00]])
      refute Accounts.get_user_by_magic_link_token(token)
    end
  end

  describe "login_user_by_magic_link/1" do
    test "confirms user and expires tokens" do
      user = unconfirmed_user_fixture()
      refute user.confirmed_at
      {encoded_token, hashed_token} = generate_user_magic_link_token(user)

      assert {:ok, {user, [%{token: ^hashed_token}]}} =
               Accounts.login_user_by_magic_link(encoded_token)

      assert user.confirmed_at
    end

    test "returns user and (deleted) token for confirmed user" do
      user = user_fixture()
      assert user.confirmed_at
      {encoded_token, _hashed_token} = generate_user_magic_link_token(user)
      assert {:ok, {^user, []}} = Accounts.login_user_by_magic_link(encoded_token)
      # one time use only
      assert {:error, :not_found} = Accounts.login_user_by_magic_link(encoded_token)
    end

    test "confirming a user with a pending member profile does not notify position holders" do
      # Leadership hears about a member at registration (see the registration
      # LiveView tests), so confirming later must not send a second notice.
      holder = McEmcommFixtures.member_fixture()
      flagged = McEmcommFixtures.position_fixture(%{notify_on_new_member: true})
      {:ok, _} = Members.assign_position(holder, flagged)

      user = unconfirmed_user_fixture()
      {:ok, _member} = Members.create_member(%{user_id: user.id, name: "Newcomer"})
      {encoded_token, _hashed_token} = generate_user_magic_link_token(user)

      assert {:ok, {%{confirmed_at: %DateTime{}}, _}} =
               Accounts.login_user_by_magic_link(encoded_token)

      refute_receive {:email, %Swoosh.Email{subject: "New member awaiting approval" <> _}}
    end

    test "raises when unconfirmed user has password set" do
      user = unconfirmed_user_fixture()
      {1, nil} = Repo.update_all(User, set: [hashed_password: "hashed"])
      {encoded_token, _hashed_token} = generate_user_magic_link_token(user)

      assert_raise RuntimeError, ~r/magic link log in is not allowed/, fn ->
        Accounts.login_user_by_magic_link(encoded_token)
      end
    end
  end

  describe "delete_user_session_token/1" do
    test "deletes the token" do
      user = user_fixture()
      token = Accounts.generate_user_session_token(user)
      assert Accounts.delete_user_session_token(token) == :ok
      refute Accounts.get_user_by_session_token(token)
    end
  end

  describe "deliver_login_instructions/2" do
    setup do
      %{user: unconfirmed_user_fixture()}
    end

    test "sends token through notification", %{user: user} do
      token =
        extract_user_token(fn url ->
          Accounts.deliver_login_instructions(user, url)
        end)

      {:ok, token} = Base.url_decode64(token, padding: false)
      assert user_token = Repo.get_by(UserToken, token: :crypto.hash(:sha256, token))
      assert user_token.user_id == user.id
      assert user_token.sent_to == user.email
      assert user_token.context == "login"
    end
  end

  describe "totp_enabled?/1" do
    test "is false for a fresh user and nil" do
      refute Accounts.totp_enabled?(user_fixture())
      refute Accounts.totp_enabled?(nil)
    end

    test "is true once TOTP is confirmed" do
      %{user: user} = user_with_totp_fixture()
      assert Accounts.totp_enabled?(user)
    end
  end

  describe "generate_totp_secret/0" do
    test "returns a fresh 20-byte secret each time" do
      a = Accounts.generate_totp_secret()
      b = Accounts.generate_totp_secret()
      assert byte_size(a) == 20
      assert a != b
    end
  end

  describe "totp_provisioning_uri/2" do
    test "encodes the issuer, account, and secret" do
      user = user_fixture()
      secret = Accounts.generate_totp_secret()
      uri = URI.parse(Accounts.totp_provisioning_uri(user, secret))

      assert uri.scheme == "otpauth"
      assert uri.host == "totp"
      assert URI.decode(uri.path) == "/Monroe County ARES/RACES:#{user.email}"

      query = URI.decode_query(uri.query)
      assert query["issuer"] == "Monroe County ARES/RACES"
      assert query["secret"] == Base.encode32(secret, padding: false)
    end
  end

  describe "enable_totp/3" do
    setup do
      %{user: user_fixture(), secret: Accounts.generate_totp_secret()}
    end

    test "rejects a wrong code and persists nothing", %{user: user, secret: secret} do
      assert {:error, :invalid_code} = Accounts.enable_totp(user, secret, "000000")
      reloaded = Accounts.get_user!(user.id)
      refute reloaded.totp_secret
      refute Accounts.totp_enabled?(reloaded)
      assert Accounts.count_unused_recovery_codes(user) == 0
    end

    test "stores the secret and issues hashed recovery codes", %{user: user, secret: secret} do
      assert {:ok, {user, codes}} = Accounts.enable_totp(user, secret, totp_code(secret))

      assert user.totp_secret == secret
      assert %DateTime{} = user.totp_confirmed_at
      assert %DateTime{} = user.totp_last_used_at
      assert Accounts.totp_enabled?(user)

      assert length(codes) == RecoveryCode.code_count()
      assert Enum.all?(codes, &Regex.match?(~r/^[a-z2-7]{4}(-[a-z2-7]{4}){3}$/, &1))
      assert length(Enum.uniq(codes)) == length(codes)

      stored = Repo.all(from(r in RecoveryCode, where: r.user_id == ^user.id))
      assert length(stored) == RecoveryCode.code_count()
      refute Enum.any?(stored, &(&1.hashed_code in codes))
      assert Enum.all?(stored, &is_nil(&1.used_at))
    end

    test "re-enabling replaces the recovery codes", %{user: user, secret: secret} do
      {:ok, {user, [old | _]}} = Accounts.enable_totp(user, secret, totp_code(secret))
      {:ok, {user, [new | _]}} = Accounts.enable_totp(user, secret, totp_code(secret))

      assert {:error, :invalid_code} = Accounts.verify_recovery_code(user, old)
      assert :ok = Accounts.verify_recovery_code(user, new)
    end
  end

  describe "disable_totp/1" do
    test "clears the secret and deletes recovery codes" do
      %{user: user, recovery_codes: [code | _]} = user_with_totp_fixture()

      assert {:ok, user} = Accounts.disable_totp(user)
      refute user.totp_secret
      refute user.totp_confirmed_at
      refute user.totp_last_used_at
      refute Accounts.totp_enabled?(user)
      assert Accounts.count_unused_recovery_codes(user) == 0
      assert {:error, :invalid_code} = Accounts.verify_recovery_code(user, code)
    end

    test "is idempotent for a user without TOTP" do
      user = user_fixture()
      assert {:ok, user} = Accounts.disable_totp(user)
      refute Accounts.totp_enabled?(user)
    end
  end

  describe "verify_totp/3" do
    setup do
      user_with_totp_fixture()
    end

    test "accepts the current code and records its use", %{user: user, secret: secret} do
      before = user.totp_last_used_at
      assert :ok = Accounts.verify_totp(user, totp_code(secret), :password)
      assert DateTime.after?(Accounts.get_user!(user.id).totp_last_used_at, before)
    end

    test "rejects a wrong code", %{user: user} do
      assert {:error, :invalid_code} = Accounts.verify_totp(user, "000000", :password)
    end

    test "rejects a replayed code", %{user: user, secret: secret} do
      code = totp_code(secret)
      assert :ok = Accounts.verify_totp(user, code, :password)

      assert {:error, :invalid_code} =
               Accounts.verify_totp(Accounts.get_user!(user.id), code, :password)
    end

    test "rejects a user without TOTP" do
      assert {:error, :invalid_code} = Accounts.verify_totp(user_fixture(), "123456", :password)
    end
  end

  describe "verify_recovery_code/2" do
    setup do
      user_with_totp_fixture()
    end

    test "accepts a code exactly once", %{user: user, recovery_codes: [code | _]} do
      assert :ok = Accounts.verify_recovery_code(user, code)
      assert {:error, :invalid_code} = Accounts.verify_recovery_code(user, code)
      assert Accounts.count_unused_recovery_codes(user) == RecoveryCode.code_count() - 1
    end

    test "ignores case, dashes, and whitespace", %{user: user, recovery_codes: [code | _]} do
      messy = " #{code |> String.replace("-", " ") |> String.upcase()} "
      assert :ok = Accounts.verify_recovery_code(user, messy)
    end

    test "rejects unknown codes and another user's codes", %{user: user} do
      assert {:error, :invalid_code} = Accounts.verify_recovery_code(user, "zzzz-zzzz-zzzz-zzzz")

      %{recovery_codes: [other | _]} = user_with_totp_fixture()
      assert {:error, :invalid_code} = Accounts.verify_recovery_code(user, other)
    end
  end

  describe "verify_two_factor/3" do
    setup do
      user_with_totp_fixture()
    end

    test "treats six digits as an authenticator code", %{user: user, secret: secret} do
      assert {:ok, :totp} = Accounts.verify_two_factor(user, " #{totp_code(secret)} ", :password)
      assert {:error, :invalid_code} = Accounts.verify_two_factor(user, "000000", :password)
    end

    test "treats anything else as a recovery code", %{user: user, recovery_codes: [code | _]} do
      assert {:ok, :recovery_code} = Accounts.verify_two_factor(user, code, :password)
      assert {:error, :invalid_code} = Accounts.verify_two_factor(user, "not-a-code", :password)
    end
  end

  # SPEC §9.3
  describe "two-factor lock" do
    setup do
      user_with_totp_fixture()
    end

    @lock_subject "Failed attempts to log in to your account"

    defp wrong_code(user, factor \\ :password),
      do: Accounts.verify_two_factor(user, "000000", factor)

    defp lock_out(user, factor \\ :password) do
      for _ <- 1..4, do: assert({:error, :invalid_code} = wrong_code(user, factor))
      assert {:error, {:locked, until}} = wrong_code(user, factor)
      until
    end

    defp expire_lock(user) do
      past = DateTime.add(DateTime.utc_now(:second), -1)

      Repo.update_all(from(t in TwoFactorThrottle, where: t.user_id == ^user.id),
        set: [locked_until: past]
      )
    end

    defp seconds_left(until), do: DateTime.diff(until, DateTime.utc_now())

    test "refuses even the right code, without extending the lock", %{user: user, secret: secret} do
      until = lock_out(user)
      assert_in_delta seconds_left(until), 15 * 60, 5

      assert {:error, {:locked, ^until}} =
               Accounts.verify_two_factor(user, totp_code(secret), :password)
    end

    test "leaves the other login method and recovery codes working", %{
      user: user,
      secret: secret,
      recovery_codes: [code | _]
    } do
      lock_out(user)
      assert {:ok, :recovery_code} = Accounts.verify_two_factor(user, code, :password)
      assert {:ok, :totp} = Accounts.verify_two_factor(user, totp_code(secret), :magic_link)
      assert {:error, {:locked, _}} = wrong_code(user)
    end

    test "does not count wrong recovery codes", %{user: user, secret: secret} do
      for _ <- 1..6, do: Accounts.verify_two_factor(user, "not-a-code", :password)
      assert {:ok, :totp} = Accounts.verify_two_factor(user, totp_code(secret), :password)
    end

    test "doubles after each expiry, up to a day", %{user: user} do
      lock_out(user)

      for hours <- [0.5, 1, 2, 4, 8, 16, 24, 24] do
        expire_lock(user)
        assert {:error, {:locked, until}} = wrong_code(user)
        assert_in_delta seconds_left(until), hours * 3600, 5
      end
    end

    test "a right code after the lock expires starts the count over", %{
      user: user,
      secret: secret
    } do
      lock_out(user)
      expire_lock(user)
      assert {:ok, :totp} = Accounts.verify_two_factor(user, totp_code(secret), :password)
      assert {:error, :invalid_code} = wrong_code(user)
    end

    test "changing the password clears only the password count", %{user: user} do
      lock_out(user)
      lock_out(user, :magic_link)

      {:ok, _} =
        Accounts.update_user_password(user, %{
          current_password: valid_user_password(),
          password: "a brand new password"
        })

      assert {:error, :invalid_code} = wrong_code(user)
      assert {:error, {:locked, _}} = wrong_code(user, :magic_link)
    end

    test "turning two-factor off clears both counts", %{user: user} do
      lock_out(user)
      lock_out(user, :magic_link)
      {:ok, user} = Accounts.disable_totp(user)
      refute Repo.exists?(from t in TwoFactorThrottle, where: t.user_id == ^user.id)
    end

    test "emails the account once per streak", %{user: user} do
      lock_out(user)

      assert_receive {:email, %{subject: @lock_subject} = email}
      assert [{_, address}] = email.to
      assert address == user.email
      assert email.text_body =~ "correct password"
      assert email.text_body =~ "/users/log-in"

      expire_lock(user)
      assert {:error, {:locked, _}} = wrong_code(user)
      refute_receive {:email, %{subject: @lock_subject}}, 100
    end

    test "the email says when a login link was used", %{user: user} do
      lock_out(user, :magic_link)
      assert_receive {:email, %{subject: @lock_subject} = email}
      assert email.text_body =~ "opened a login link"
      refute email.text_body =~ "correct password"
    end
  end

  describe "regenerate_recovery_codes/1" do
    test "issues a fresh batch and invalidates the old one" do
      %{user: user, recovery_codes: [old | _]} = user_with_totp_fixture()

      assert {:ok, codes} = Accounts.regenerate_recovery_codes(user)
      assert length(codes) == RecoveryCode.code_count()
      refute old in codes
      assert {:error, :invalid_code} = Accounts.verify_recovery_code(user, old)
      assert :ok = Accounts.verify_recovery_code(user, hd(codes))
    end

    test "refuses when TOTP is off" do
      assert {:error, :totp_disabled} = Accounts.regenerate_recovery_codes(user_fixture())
    end
  end

  describe "count_unused_recovery_codes/1" do
    test "tracks use and disabling" do
      %{user: user, recovery_codes: [code | _]} = user_with_totp_fixture()
      assert Accounts.count_unused_recovery_codes(user) == RecoveryCode.code_count()

      :ok = Accounts.verify_recovery_code(user, code)
      assert Accounts.count_unused_recovery_codes(user) == RecoveryCode.code_count() - 1

      {:ok, user} = Accounts.disable_totp(user)
      assert Accounts.count_unused_recovery_codes(user) == 0
    end
  end

  describe "inspect/2 for the User module" do
    test "does not include password" do
      refute inspect(%User{password: "123456"}) =~ "password: \"123456\""
    end

    test "does not include the TOTP secret" do
      refute inspect(%User{totp_secret: "supersecret"}) =~ "supersecret"
    end
  end
end
