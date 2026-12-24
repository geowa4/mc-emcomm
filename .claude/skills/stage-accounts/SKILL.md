---
name: stage-accounts
description: Manage accounts on the stage instance from the release. Create the first administrator, promote a later one, reset a member's lost two-factor authentication, or revoke MCP connector tokens for one member or for everyone. Use when asked to make someone an admin on stage, when a member is locked out by two-factor, or when a Claude connection must be cut off.
---

# Stage accounts

These commands run in the live stage node over SSH and act on real people's
accounts. The website does the rest: approving, inviting, deactivating and
leadership positions are admin pages there.

**Before any change**, the user must have named the account by email address in
this conversation. Do not infer it from a name or a call sign. Say what you are
about to do to which account and get their confirmation.

## Running a command

```sh
HOST=$(doctl compute droplet get mc-emcomm-stage --format PublicIPv4 --no-header)
ssh root@"$HOST" bash -s <<'REMOTE'
set -a; . /etc/mc-emcomm/app.env; set +a
/opt/mc-emcomm/_build/prod/rel/mc_emcomm/bin/mc_emcomm rpc '<EXPR>' </dev/null
REMOTE
```

- Set `HOST` in the same shell call; look it up each time.
- `rpc` evaluates on the running node, prints what the expression prints, and
  does not print its value. `</dev/null` keeps it from reading the rest of the
  script.
- If the app is down, `eval` in place of `rpc` works for the `McEmcomm.Release`
  functions only, which start the Repo themselves.
- `EXPR` is in single quotes and the email in an Elixir string: stop if a value
  contains a quote, a backslash or `#{`.
- Never print `app.env`, a token, or a login link.

**A new `McEmcomm.Release` function is on stage only after a deploy** (the
`deploy-stage` skill). An `UndefinedFunctionError` means the running release is
older than the function.

## Look at the account first

Changes nothing. Use it before and after each action below:

```elixir
email = "<email>"; u = McEmcomm.Accounts.get_user_by_email(email); m = u && McEmcomm.Members.get_member_by_user_id(u.id); IO.inspect(%{found: u != nil, confirmed: u && u.confirmed_at != nil, admin_flag: u && u.is_admin, two_factor: McEmcomm.Accounts.totp_enabled?(u), call_sign: m && m.call_sign, status: m && m.status})
```

Any of a member's addresses finds them. `admin_flag` is false for someone who is
an administrator through a leadership position.

## Create the first administrator

For a database with no administrator; nothing in a deploy creates one, and
`priv/repo/seeds.exs` is for development only. Once there is an administrator,
others register or are invited on the site.

Get three values from the user: email, name, and call sign.

```sh
HOST=$(doctl compute droplet get mc-emcomm-stage --format PublicIPv4 --no-header)
ssh root@"$HOST" bash -s <<'REMOTE'
set -euo pipefail
dir=$(mktemp -d); trap 'rm -rf "$dir"' EXIT
cat > "$dir/admin.exs" <<'SCRIPT'
alias McEmcomm.{Accounts, Members, Release}
email = "<email>"
name = "<name>"
call_sign = "<call sign>"

user =
  case Accounts.get_user_by_email(email) do
    nil -> {:ok, user} = Accounts.register_user(%{email: email}); user
    user -> user
  end

if is_nil(Members.get_member_by_user_id(user.id)) do
  {:ok, _} = Members.create_member(%{user_id: user.id, name: name, call_sign: call_sign})
end

{:ok, user} = Release.promote_admin(email)
url = &(McEmcommWeb.Endpoint.url() <> "/users/log-in/" <> &1)

case Accounts.deliver_login_instructions(user, url) do
  {:ok, _} -> IO.puts("Login link sent")
  {:error, reason} -> IO.puts("Login link NOT sent: #{inspect(reason)}")
end
SCRIPT
set -a; . /etc/mc-emcomm/app.env; set +a
/opt/mc-emcomm/_build/prod/rel/mc_emcomm/bin/mc_emcomm rpc \
  "Code.eval_file(\"$dir/admin.exs\"); :ok" </dev/null
REMOTE
```

Expect "is now an administrator" and "Login link sent". It is safe to run again;
each run sends a new link. Mail goes through Resend, so this also tests mail.

Tell the user that the new administrator must open the emailed link within 15
minutes, which confirms the address, and should then set a password and turn on
two-factor authentication.

## Promote a later administrator

The person has registered on the site and confirmed their address, so the lookup
shows `confirmed: true` and a `status`. If not, have them do that first.

```elixir
McEmcomm.Release.promote_admin("<email>")
```

It is idempotent. It also approves the member profile, with an audit row and no
email, and refuses an account that has no profile. Deactivating or rejecting the
member on the site removes the flag.

## Reset two-factor authentication

Only for a member who has lost both the authenticator and all recovery codes.
This removes a protection, and a request for it is what an attacker would send.
**The user must tell you that they confirmed the member's identity outside the
channel the request came in**, such as by phone or in person. If they have not
said so, ask and wait.

```elixir
McEmcomm.Release.disable_totp("<email>")
```

It is idempotent. It deletes the secret and the recovery codes and leaves
existing sessions signed in. The member logs in with a password or an emailed
link and should turn two-factor back on in the account settings.

## Revoke connector tokens

This signs Claude clients out of `/mcp`. They can reconnect through the consent
screen, so it does not keep anyone out. To do that, an administrator deactivates
the membership on the site: every tool call checks the live role, so it takes
effect at once.

**One member:**

```elixir
McEmcomm.Release.revoke_connector_tokens("<email>")
```

It prints how many connections it revoked. 0 means there was none.

**Everyone:** every member has to reconnect, so confirm that the user means all
members and not one.

```elixir
import Ecto.Query; alias McEmcomm.OAuth.{Token, Tokens}; families = McEmcomm.Repo.all(from t in Token, where: is_nil(t.revoked_at), distinct: true, select: t.family_id); Enum.each(families, &Tokens.revoke_family/1); IO.puts("Revoked #{length(families)}")
```

## Report

Give the account, what the command printed, and the lookup afterwards. A member
whose two-factor was reset, or whose connections were cut, should be told by the
user.
