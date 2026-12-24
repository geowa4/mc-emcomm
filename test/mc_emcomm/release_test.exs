defmodule McEmcomm.ReleaseTest do
  use McEmcomm.DataCase, async: true

  import ExUnit.CaptureIO
  import McEmcomm.AccountsFixtures

  alias McEmcomm.Accounts
  alias McEmcomm.Accounts.User
  alias McEmcomm.OAuth
  alias McEmcomm.OAuth.Tokens
  alias McEmcomm.OAuthFixtures
  alias McEmcomm.Release

  describe "promote_admin/1" do
    test "approves the profile and grants the admin flag" do
      %{user: user} = McEmcomm.McEmcommFixtures.pending_member_fixture()

      {result, output} = with_io(fn -> Release.promote_admin(user.email) end)

      assert {:ok, %User{is_admin: true}} = result
      assert output =~ "is now an administrator"
      assert Accounts.get_user!(user.id).is_admin
      assert McEmcomm.Members.get_member_by_user_id(user.id).status == :approved
    end

    test "refuses an account with no member profile" do
      user = user_fixture()

      {result, _output} = with_io(fn -> Release.promote_admin(user.email) end)

      assert result == {:error, :no_profile}
      refute Accounts.get_user!(user.id).is_admin
    end

    test "reports an unknown email without raising" do
      {result, output} = with_io(fn -> Release.promote_admin("nobody@example.com") end)

      assert result == {:error, :not_found}
      assert output =~ "No user found"
    end
  end

  describe "disable_totp/1" do
    test "turns off two-factor authentication for the user with that email" do
      %{user: user, recovery_codes: [code | _]} = user_with_totp_fixture()

      {result, output} = with_io(fn -> Release.disable_totp(user.email) end)

      assert {:ok, %User{totp_secret: nil}} = result
      assert output =~ "Two-factor authentication disabled"
      refute Accounts.totp_enabled?(Accounts.get_user!(user.id))
      assert {:error, :invalid_code} = Accounts.verify_recovery_code(user, code)
    end

    test "reports an unknown email without raising" do
      {result, output} = with_io(fn -> Release.disable_totp("nobody@example.com") end)

      assert result == {:error, :not_found}
      assert output =~ "No user found"
    end
  end

  describe "revoke_connector_tokens/1" do
    test "revokes every connection of that user and leaves other members connected" do
      %{user: user} = McEmcomm.McEmcommFixtures.member_fixture()
      %{user: other} = McEmcomm.McEmcommFixtures.member_fixture()
      desktop = OAuthFixtures.tokens_fixture(user, client_id: "desktop")
      code = OAuthFixtures.tokens_fixture(user, client_id: "code")
      others = OAuthFixtures.tokens_fixture(other)

      {result, output} = with_io(fn -> Release.revoke_connector_tokens(user.email) end)

      assert {:ok, %User{}} = result
      assert output =~ "Revoked 2 connector connection(s)"

      for issued <- [desktop, code] do
        assert {:error, :invalid_token} =
                 Tokens.verify_access(issued.access_token, OAuth.resource_url())
      end

      assert {:error, :invalid_grant} = Tokens.refresh(desktop.refresh_token, "desktop")
      assert {:ok, _token} = Tokens.verify_access(others.access_token, OAuth.resource_url())
    end

    test "is idempotent" do
      %{user: user} = McEmcomm.McEmcommFixtures.member_fixture()
      OAuthFixtures.tokens_fixture(user)
      with_io(fn -> Release.revoke_connector_tokens(user.email) end)

      {result, output} = with_io(fn -> Release.revoke_connector_tokens(user.email) end)

      assert {:ok, %User{}} = result
      assert output =~ "Revoked 0 connector connection(s)"
    end

    test "reports an unknown email without raising" do
      {result, output} =
        with_io(fn -> Release.revoke_connector_tokens("nobody@example.com") end)

      assert result == {:error, :not_found}
      assert output =~ "No user found"
    end
  end
end
