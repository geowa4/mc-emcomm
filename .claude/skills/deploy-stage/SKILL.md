---
name: deploy-stage
description: Deploy, verify, retry, or roll back the stage instance at stage.monroecountyemcomm.org. Use when asked to deploy, ship, or release to stage, to check which commit stage runs, or to undo a stage deploy.
---

# Deploy stage

Stage is one DigitalOcean droplet. Pushing a commit to its bare repository
builds the release there, migrates the database, and restarts the app.
`deploy/do/git-push.sh` is the only delivery path. DEPLOY.md describes the
infrastructure.

Deploy only when the user asked for it. A request to commit or push is not a
request to deploy.

## 1. Look at what would ship

```sh
HOST=$(doctl compute droplet get mc-emcomm-stage --format PublicIPv4 --no-header)
ssh -o BatchMode=yes root@"$HOST" systemctl is-active app cloudflared-stage
curl -s https://stage.monroecountyemcomm.org/healthz/version   # {"version":"<deployed sha>"}

git status --short
git log --oneline <deployed sha>..HEAD
git diff --stat <deployed sha> HEAD -- priv/repo/migrations config/runtime.exs deploy mise.toml
gh run list --workflow ci.yml --commit "$(git rev-parse HEAD)"
```

Look the address up each time: it changes when the droplet is rebuilt.

- **Uncommitted changes** do not ship. The pre-push hook tests the working tree,
  so deploy the checked-out commit from a clean tree.
- **Migrations**: the old release serves against the new schema until the
  restart, so they must be expand-contract (CONTRIBUTING.md § Database &
  migrations).
- **`config/runtime.exs`**: a newly required variable must be in
  `/etc/mc-emcomm/app.env` on the droplet before the deploy.
- **Erlang or Elixir version in `mise.toml`**: first run
  `ssh root@"$HOST" bash -s < deploy/do/bootstrap.sh`.

Tell the user the commit, what has changed since the deployed one, and anything
found above. Get their confirmation before continuing.

## 2. Deploy

```sh
deploy/do/git-push.sh "$HOST" <full sha>
```

Run it in the background, without a short timeout. If the repository's git
hooks are enabled, it first runs `mix prepush` locally, which needs the
development database (`mix podman.up`). The build then runs on the droplet while
the push stays connected. Fix what the hook reports; do not pass `--no-verify`.

**Exit code 0 does not mean the deploy worked.** Git ignores the exit status of
the post-receive hook, so a failed build or migration still ends in a successful
push. Read the `remote:` output, then verify.

## 3. Verify

```sh
curl -s https://stage.monroecountyemcomm.org/healthz/version   # the sha you pushed
curl -s https://stage.monroecountyemcomm.org/healthz/ready     # ready
curl -s https://stage.monroecountyemcomm.org/.well-known/oauth-protected-resource | jq -r .resource
#  => https://stage.monroecountyemcomm.org/mcp   (exactly)
curl -si https://stage.monroecountyemcomm.org/mcp -X POST \
  -H 'Content-Type: application/json' -d '{}' | grep -iE '^HTTP|www-authenticate'
#  => 401, with Bearer resource_metadata="..."
```

The app needs a few seconds after the restart. If it does not become ready:

```sh
ssh root@"$HOST" 'systemctl status app --no-pager; journalctl -u app -n 200 --no-pager'
```

Report the deployed sha and the result of each check.

## If the deploy failed

The old release is still running and `/healthz/version` still reports it. If the
failure was in the migration, the release on disk is already the new one, and a
crash or reboot would start it against the old schema, so fix it promptly.

- **The code is at fault**: commit the fix and deploy the new commit.
- **The cause was outside the code** (a missing variable, the network, a dropped
  connection): pushing the same commit again does nothing, because git reports
  "Everything up-to-date" and the hook does not run. Check that no deploy is
  still running, then run it again on the droplet:

  ```sh
  ssh root@"$HOST" 'pgrep -af deploy/do/deploy.sh'
  ssh root@"$HOST" 'GIT_SHA=<full sha> /opt/mc-emcomm/deploy/do/deploy.sh'
  ```

`deploy.sh` stops with "missing from /etc/mc-emcomm/app.env" when the droplet was
never fully provisioned (DEPLOY.md § Provisioning). Never print `app.env`: it
holds credentials.

## Roll back

This force-pushes over the deployed commit and does not reverse migrations.
Check that the older code works with the current schema, name the target commit
to the user, and get their confirmation:

```sh
git remote get-url do-stage          # must be the current $HOST
git push do-stage +<full sha>:refs/heads/trunk
```

It rebuilds the older commit, so allow the same time as a deploy, then verify as
above.

## Another branch

`DEPLOY_BRANCH` (default `trunk`) names the branch pushed to, and `git-push.sh`
installs the hook for that one branch. Use the same value when rolling back.
