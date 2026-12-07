defmodule McEmcomm.Members.MemberNotifierFailureTest do
  # Synchronous: swaps the global mailer adapter.
  use ExUnit.Case, async: false

  alias McEmcomm.Accounts.User
  alias McEmcomm.Members.Member
  alias McEmcomm.Members.MemberNotifier

  setup do
    previous = Application.fetch_env!(:mc_emcomm, McEmcomm.Mailer)
    on_exit(fn -> Application.put_env(:mc_emcomm, McEmcomm.Mailer, previous) end)
    Application.put_env(:mc_emcomm, McEmcomm.Mailer, adapter: McEmcomm.FailingMailAdapter)
  end

  test "one failed delivery does not stop the others" do
    recipients = [%User{id: 1, email: "a@example.com"}, %User{id: 2, email: "b@example.com"}]

    assert {:error, [{1, _}, {2, _}]} =
             MemberNotifier.deliver_new_member_notice(
               %Member{name: "Pat Example"},
               %User{email: "pat@example.com"},
               recipients
             )
  end
end
