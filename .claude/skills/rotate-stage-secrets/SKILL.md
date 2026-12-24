---
name: rotate-stage-secrets
description: Rotate or replace a credential of the stage instance without its value being shown. Covers the database password, the Spaces key, the Resend API key and webhook secret, MAIL_FROM, and the static MCP client. Use when asked to rotate, reset, or change one, or when one has leaked.
---

# Rotate stage secrets

The app's credentials live in `/etc/mc-emcomm/app.env` on the droplet, readable
by root only. `scripts/rotate.sh` in this directory replaces them there and
restarts the app.

**No secret value may reach this conversation.** Do not print `app.env`, do not
run `doctl` with `--show` where its output is visible, do not ask the user to
paste a value, and do not put one in a command. If a value does appear, tell the
user and rotate it again.

## 1. Check and confirm

```sh
rotate=.claude/skills/rotate-stage-secrets/scripts/rotate.sh
$rotate check
```

This only reads. It confirms that the droplet answers, that `app.env` uses the
cluster and the key about to be rotated, and that no deploy is running. Set
`STAGE_NAME` or `DB_CLUSTER` if those resources have other names.

Tell the user which credential will change and what it interrupts, and get their
confirmation. Every rotation restarts the app.

| Credential | Command | Interrupts |
| --- | --- | --- |
| Database password | `$rotate database` | New database connections fail from the reset until the restart, usually seconds |
| Spaces key | `$rotate spaces` | Upload and download links already on an open page stop working |
| Static MCP client | `$rotate mcp-client` | Claude connections that use the old secret must be reconnected |
| Resend values | the user runs `set` | Nothing beyond the restart, if the old value is deleted last |

## 2. Rotate

### Database password

`$rotate database` resets the `mc_emcomm` user, installs the new `DATABASE_URL`,
restarts, and waits for `/healthz/ready`. Do not interrupt it.

### Spaces key

`$rotate spaces` creates a key for the bucket, checks it against the bucket,
installs it, waits for the app, and only then deletes the old key. The check
lists the bucket and does not write to it, so finish by uploading and opening a
file on the site, or ask the user to.

### Static MCP client

`$rotate mcp-client` keeps the client id and replaces the secret. The client is
optional: if `check` says it is not configured, this creates one, so ask first.
The user needs both values for Claude's **Advanced settings** and reads them in
their own terminal window, not through you:

```sh
ssh root@HOST grep ^MC_EMCOMM_MCP_STATIC_CLIENT_ /etc/mc-emcomm/app.env
```

### Resend

Only the user can get these values, from the Resend dashboard. Ask them to:

1. Create the new API key (sending access), or a new webhook for
   `https://stage.monroecountyemcomm.org/webhooks/resend` subscribed to the same
   events. Keep the old one for now.
2. Run this from the repository root in their own terminal window, naming one
   value or both, and paste each at its hidden prompt:

   ```sh
   .claude/skills/rotate-stage-secrets/scripts/rotate.sh set RESEND_API_KEY RESEND_WEBHOOK_SECRET
   ```

   It needs a real terminal, so it does not work through you or the `!` prefix.
3. Check it: request a login link on the site and see that it arrives, or see the
   webhook's next delivery succeed in the dashboard.
4. Delete the old key or webhook.

`MAIL_FROM` is not a secret, so you can set it: `$rotate set MAIL_FROM=ADDRESS`.
Use a bare address on the verified domain. The app adds the display name, and
Resend rejects a doubled one with a 422.

### Database admin password

The app does not use `doadmin`, so nothing needs updating or restarting. Discard
the output:

```sh
doctl databases user reset <cluster-id> doadmin >/dev/null
```

## If it stopped halfway

`app.env` is replaced in one step, so it holds either the old values or the new
ones, never part of each. The script's last message says how far it got.

- **Database**: run `$rotate database --no-reset`. It installs whatever password
  is current and restarts, and is safe to repeat. Stage stays down until it
  succeeds, so do this first and investigate afterwards.
- **Spaces**: the old key is deleted last, so stage keeps working. Compare the key
  in use with the keys that exist (ids are not secret), delete the unused one,
  and run `$rotate spaces` again if the old one is still in use:

  ```sh
  ssh root@HOST grep ^AWS_ACCESS_KEY_ID= /etc/mc-emcomm/app.env
  doctl spaces keys list --format Name,AccessKey,CreatedAt
  doctl spaces keys delete <unused id>
  ```

- **Static MCP client, Resend**: run the same command again.
- **Installed but not ready**: read the log with
  `ssh root@HOST journalctl -u app -n 200 --no-pager`. A database password error
  means `$rotate database --no-reset`. A certificate error means the cluster was
  rebuilt: fetch its CA again (DEPLOY.md § Database access and TLS).

`HOST` is
`doctl compute droplet get mc-emcomm-stage --format PublicIPv4 --no-header`.

Report which credential changed, that `/healthz/ready` answers `ready`, and
anything the user still has to do. Never report a value.
