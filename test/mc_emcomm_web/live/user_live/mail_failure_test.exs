defmodule McEmcommWeb.UserLive.MailFailureTest do
  # Swaps the global mailer config, so it cannot share the VM with other tests.
  use McEmcommWeb.ConnCase, async: false

  import ExUnit.CaptureLog
  import Phoenix.LiveViewTest
  import McEmcomm.AccountsFixtures

  alias McEmcomm.Accounts

  # The fixtures confirm their users through the mailer, so they must run
  # before the adapter is swapped for the failing one.
  setup do
    %{user: user_fixture(), two_factor: user_with_totp_fixture()}
  end

  setup do
    original = Application.get_env(:mc_emcomm, McEmcomm.Mailer)

    Application.put_env(
      :mc_emcomm,
      McEmcomm.Mailer,
      Keyword.put(original, :adapter, McEmcomm.FailingMailAdapter)
    )

    on_exit(fn -> Application.put_env(:mc_emcomm, McEmcomm.Mailer, original) end)
    :ok
  end

  describe "registration" do
    test "keeps the account and explains how to get a link", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/users/register")
      email = unique_user_email()
      form = form(lv, "#registration_form", user: valid_user_attributes(email: email))

      log =
        capture_log(fn ->
          {:ok, _lv, html} = form |> render_submit() |> follow_redirect(conn, ~p"/users/log-in")

          assert html =~ "confirmation email could not be sent"
          refute html =~ "An email was sent"
        end)

      assert Accounts.get_user_by_email(email)
      assert log =~ "Could not deliver confirmation instructions"
      assert log =~ "API key is invalid"
    end
  end

  describe "magic link login" do
    test "keeps the neutral flash and logs the failure", %{conn: conn, user: user} do
      {:ok, lv, _html} = live(conn, ~p"/users/log-in")

      log =
        capture_log(fn ->
          {:ok, _lv, html} =
            form(lv, "#login_form_magic", user: %{email: user.email})
            |> render_submit()
            |> follow_redirect(conn, ~p"/users/log-in")

          assert html =~ "If your email is in our system"
          refute html =~ "could not be sent"
        end)

      assert log =~ "Could not deliver login instructions"
    end
  end

  describe "two-factor lock" do
    test "holds, and a recovery code still logs in", %{
      two_factor: %{user: user, recovery_codes: [code | _]}
    } do
      attempt = fn code ->
        build_conn()
        |> put_pending_two_factor(user)
        |> post(~p"/users/two-factor", %{"user" => %{"code" => code}})
      end

      log =
        capture_log(fn ->
          for _ <- 1..5, do: attempt.("000000")
          wait_for_tasks()
        end)

      assert log =~ "Could not deliver two-factor lock notice for user #{user.id}"
      refute log =~ user.email
      assert {:error, {:locked, _}} = Accounts.verify_totp(user, "000000", :password)
      assert code |> attempt.() |> get_session(:user_token)
    end

    defp wait_for_tasks do
      for pid <- Task.Supervisor.children(McEmcomm.TaskSupervisor) do
        ref = Process.monitor(pid)
        assert_receive {:DOWN, ^ref, :process, ^pid, _}, 1_000
      end
    end
  end

  describe "email change" do
    test "reports the failure and leaves the email unchanged", %{conn: conn, user: user} do
      conn = log_in_user(conn, user)
      {:ok, lv, _html} = live(conn, ~p"/users/settings")

      log =
        capture_log(fn ->
          result =
            lv
            |> form("#email_form", %{"user" => %{"email" => unique_user_email()}})
            |> render_submit()

          assert result =~ "confirmation email could not be sent"
          refute result =~ "A link to confirm your email"
        end)

      assert Accounts.get_user_by_email(user.email)
      assert log =~ "Could not deliver email change instructions"
    end
  end
end
