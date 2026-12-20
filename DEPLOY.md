# DEPLOY.md

Operator reference: how to stand up, configure, and look after the stage
instance of this application on a Sprite, and how to operate it. Nothing here
is needed to contribute code; that reference is CONTRIBUTING.md, whose
Deployment section lists the environment variables and the blue-green
constraints the code must respect.

## Stage deployment (Sprite)

The stage instance runs on a [Sprite](https://sprites.dev) (a small Linux VM)
at **https://stage.monroecountyemcomm.org**. Deployment is **manual only**:
nothing deploys on push or on a schedule. An operator pushes the commit to the
Sprite's bare Git repository, which deploys it on receipt (see "Delivering a
release" below).

| Piece | Where it lives |
| --- | --- |
| Provisioning | `deploy/sprite/provision.sh` |
| Git delivery | `deploy/sprite/git-push.sh` (creates the bare repo, installs the hook) |
| Deploy | `deploy/sprite/deploy.sh`, run by the post-receive hook as root |
| App unit | `deploy/sprite/app.service` → `app.service` |
| Tunnel unit | `deploy/sprite/cloudflared-stage.service` → `cloudflared-stage.service` |
| Database | PostgreSQL 17 + PostGIS, the packaged `postgresql.service` |

### Provisioning

Requirements on the operator machine: the `sprite` CLI, logged in, and
`git`. From the repository root:

```sh
deploy/sprite/provision.sh mc-emcomm-stage     # default name; SPRITE_NAME also works
```

The script is idempotent; re-run it after a failure. It creates the Sprite if
it does not exist, then, as root over `sprite exec`:

1. Installs PostgreSQL 17 and PostGIS from the PGDG apt repository and enables
   `postgresql.service` under systemd. The first migration runs
   `CREATE EXTENSION postgis`, which needs the PostGIS packages.
2. Generates a random password for the `postgres` role into
   `/etc/mc-emcomm/postgres-password` (root-only, `0600`) and sets it. The app
   connects over TCP to `localhost` with SCRAM authentication.
3. Installs Erlang and Elixir through mise as system installs under
   `/usr/local/share/mise`, and points `/etc/mise/config.toml` at them.

The production database `mc_emcomm_prod` is created by `deploy.sh` on its first
run, if it does not exist.

### Toolchain pins

The versions are pinned in two places that must agree:

- `mise.toml`: `erlang = "29.2"`, `elixir = "1.20.5-otp-29"`. This is what CI
  and local development use.
- `deploy/sprite/provision.sh`: `ERLANG_VERSION` and `ELIXIR_VERSION`
  (overridable by environment variable). It installs exactly those versions and
  rewrites the Sprite's `/etc/mise/config.toml` to match.

`deploy/sprite/deploy.sh` puts those mise install directories first on `PATH`,
so the build never resolves a different Elixir through a shim. When you bump
the pin, change both files in the same commit, then re-run `provision.sh`.

### Git delivery to the bare repo

`git-push.sh` is the only delivery path:

```sh
deploy/sprite/git-push.sh mc-emcomm-stage <org> [REF]
```

- `<org>` is the Sprite organisation (the SSH host is
  `<sprite>--default--<org>@sprites.dev`).
- `REF` defaults to `HEAD`. It is pushed to the branch named by
  `DEPLOY_BRANCH` (default `trunk`); set `DEPLOY_BRANCH` in the environment to
  deploy another branch. The hook is installed for that one branch, so only a
  push to it deploys.
- The script creates `/home/sprite/mc-emcomm.git` (bare) and `/opt/mc-emcomm`
  on the first run, installs the post-receive hook, and adds a Git remote named
  `sprite-<sprite>` to your local clone.

Pushing a different branch to the bare repo stores it but does not deploy.

### Post-receive deploy

The hook in `/home/sprite/mc-emcomm.git/hooks/post-receive` runs for each
ref update. When the updated ref is `refs/heads/$DEPLOY_BRANCH` it:

1. Checks the new commit out into `/opt/mc-emcomm` with `git checkout -f`
   (as root, via `sudo`, with `safe.directory='*'`).
2. Runs `/opt/mc-emcomm/deploy/sprite/deploy.sh` as root.

`deploy.sh` is idempotent and does, in order:

- Creates the `mc_emcomm_prod` database if it is missing.
- On first run only, writes `/etc/mc-emcomm/app.env` (mode `0600`) with a fresh
  `SECRET_KEY_BASE`, `PHX_HOST=stage.monroecountyemcomm.org`,
  `MC_EMCOMM_QR_BASE_URL` for the same host, and a `DATABASE_URL` that uses the
  password from `/etc/mc-emcomm/postgres-password`. Placeholders (`re_placeholder`,
  `whsec_placeholder`, `MAIL_FROM`, `BUCKET_NAME`) must be replaced by hand.
- Builds the release: `mix deps.get --only prod`, `mix compile`,
  `mix assets.deploy`, `mix release --overwrite`.
- Runs the migrator, `_build/prod/rel/mc_emcomm/bin/migrate`.
- Installs `app.service`, runs `systemctl daemon-reload`, enables it, and
  restarts it.

If the build or migration fails, `deploy.sh` exits non-zero and the running
service is not restarted. Check the output of `git push` and fix the cause, then
push again.

To confirm a deploy on the Sprite:

```sh
curl -s https://stage.monroecountyemcomm.org/healthz/version   # => {"version":"<sha>"}
curl -s https://stage.monroecountyemcomm.org/healthz/ready     # => ready
```

### Systemd units

| Unit | Source | Purpose |
| --- | --- | --- |
| `app.service` | `deploy/sprite/app.service` | Runs the release (`bin/server`) as root from `/opt/mc-emcomm`, env from `/etc/mc-emcomm/app.env`. Restarts on failure, starts on boot. Installed by `deploy.sh`. |
| `cloudflared-stage.service` | `deploy/sprite/cloudflared-stage.service` | Runs `cloudflared tunnel run` with a tunnel token from `/etc/cloudflared/stage.env`. Restarts on failure, starts on boot. |
| `postgresql.service` | Packaged by PGDG | PostgreSQL 17 cluster. Enabled by `provision.sh`. |

`app.service` orders itself after `postgresql.service`. The tunnel unit orders
itself after `app.service`.

Install the tunnel unit once (it is not installed by `deploy.sh`):

```sh
sprite exec -s mc-emcomm-stage -- sudo sh -c '
  install -m 0644 /opt/mc-emcomm/deploy/sprite/cloudflared-stage.service /etc/systemd/system/ &&
  systemctl daemon-reload && systemctl enable --now cloudflared-stage.service'
```

Create `/etc/cloudflared/stage.env` (root, `0600`) containing
`TUNNEL_TOKEN=<token>` before enabling it. The token comes from the tunnel
created in step 1 below. Never commit it.

Inspect the services with `systemctl status app cloudflared-stage postgresql`
and `journalctl -u app -n 200 --no-pager`.

### Cloudflare Tunnel and DNS

The stage host is served through a Cloudflare Tunnel from the Sprite, so the
Sprite needs no public inbound port.

1. In the Cloudflare dashboard (Zero Trust → Networks → Tunnels), create a
   tunnel named `mc-emcomm-stage` (connector type `cloudflared`). Copy its token
   into `/etc/cloudflared/stage.env` on the Sprite as above.
2. Add a public hostname to the tunnel: subdomain `stage`, domain
   `monroecountyemcomm.org`, service `http://localhost:4000`. This is the
   ingress for `app.service`'s `PORT=4000`. Configure it on the tunnel, not
   in a local config file, because the unit runs with `--token`.
3. Create the DNS record. Adding the public hostname in step 2 normally creates
   it as a proxied CNAME to `<tunnel-id>.cfargotunnel.com`. If it is missing,
   create it by hand: type `CNAME`, name `stage`, target
   `<tunnel-id>.cfargotunnel.com`, proxied. Do not add an A record: the tunnel
   is the origin.
4. Confirm the tunnel shows as healthy in the dashboard and that
   `curl -sI https://stage.monroecountyemcomm.org/` returns the site.

Canonical URLs, sitemap, and account-email links are built from `PHX_HOST`,
which `deploy.sh` writes as `stage.monroecountyemcomm.org`. Keep it and
`MC_EMCOMM_QR_BASE_URL` in step if the host ever changes.

### Operating the stage instance

- Deploy: run `deploy/sprite/git-push.sh` by hand, as above. Nothing else
  deploys.
- Roll back: push an earlier commit to the deploy branch with
  `git push <remote> <sha>:refs/heads/trunk` (this is a manual, operator-chosen
  action).
- Secrets: edit `/etc/mc-emcomm/app.env` on the Sprite, then
  `sprite exec -s mc-emcomm-stage -- sudo systemctl restart app`.

## Runbook

The commands below run on the Sprite as root. Use this prefix, which loads the
app's environment before calling the release:

```sh
sprite exec -s mc-emcomm-stage -- sudo sh -c \
  'set -a; . /etc/mc-emcomm/app.env; set +a; /opt/mc-emcomm/_build/prod/rel/mc_emcomm/bin/mc_emcomm eval '\''<EXPR>'\'''
```

### Database

Migrations are run by `deploy.sh` through `McEmcomm.Release.migrate/0` (the
release migrator, `bin/migrate`). Keep the expand-contract rules in
CONTRIBUTING.md § Database & migrations: the old app keeps running against the
new schema until the deploy finishes.

### First administrator

Nothing in the deploy path seeds an admin: migrations only create schema, and
`priv/repo/seeds.exs` is dev-only. On a fresh database, register an account
through the site as usual, then make it an admin from the release with
`McEmcomm.Release.promote_admin("you@example.org")`.

The call is idempotent. Administrators are approved members, so it also
approves the account's member profile (writing an audit row, sending no email)
and refuses an account that has no profile. Deactivating or rejecting a member
removes the flag. An admin promoted before this rule may still be unapproved;
run the command again to approve them.

### Resetting two-factor authentication

Users can turn on TOTP two-factor authentication under Account → Manage
two-factor authentication, and receive eight single-use recovery codes when
they do. A member who has lost both their authenticator and every recovery
code cannot log in; verify who you are talking to out of band, then clear
their second factor with `McEmcomm.Release.disable_totp("you@example.org")`.

The call is idempotent. It forgets the TOTP secret and deletes the recovery
codes but leaves existing sessions alone; the member logs in with their
password or a magic link and can re-enroll from settings.

### Rotating the database password

The `postgres` role's password lives in `/etc/mc-emcomm/postgres-password` and
in `DATABASE_URL` inside `/etc/mc-emcomm/app.env`. To rotate:

```sh
sprite exec -s mc-emcomm-stage -- sudo sh -c '
  pw=$(openssl rand -hex 24) &&
  (umask 077 && printf %s "$pw" > /etc/mc-emcomm/postgres-password) &&
  runuser -u postgres -- psql -v ON_ERROR_STOP=1 -qc "ALTER USER postgres PASSWORD '\''$pw'\''" &&
  sed -i "s|^DATABASE_URL=.*|DATABASE_URL=ecto://postgres:$pw@localhost/mc_emcomm_prod|" /etc/mc-emcomm/app.env &&
  systemctl restart app'
```

Then confirm `curl -s https://stage.monroecountyemcomm.org/healthz/ready`
returns `ready`. Do not print the password to a shared log or transcript.

## MCP connector

Enabling the connector adds public endpoints on the main listener — `/mcp`,
`/oauth/register`, `/oauth/authorize`, `/oauth/token`, `/oauth/revoke`, and the
two `.well-known` OAuth documents — and nothing on the private metrics port.
The whole thing is stateless: a request is fully described by its bearer
token, headers, and body, and every token, code, and client lives in Postgres
(hashed), so no coordination is needed between requests.
Only the per-minute rate limiter counts in local memory.

The connector is off until `MC_EMCOMM_MCP_ENABLED=true` is set in
`/etc/mc-emcomm/app.env`. Edit the file and restart `app`:

```sh
# In /etc/mc-emcomm/app.env (root, 0600):
#   MC_EMCOMM_MCP_ENABLED=true
#   MC_EMCOMM_MCP_RESOURCE_URL=https://stage.monroecountyemcomm.org/mcp
#   MC_EMCOMM_OAUTH_ISSUER=https://stage.monroecountyemcomm.org
#
# Optional: a pre-registered client for Claude's "Advanced settings" path.
#   MC_EMCOMM_MCP_STATIC_CLIENT_ID=<openssl rand -hex 16>
#   MC_EMCOMM_MCP_STATIC_CLIENT_SECRET=<openssl rand -base64 32>

sprite exec -s mc-emcomm-stage -- sudo systemctl restart app

# Verify.
curl -s https://stage.monroecountyemcomm.org/.well-known/oauth-protected-resource | jq .resource
#  => "https://stage.monroecountyemcomm.org/mcp"  (must equal the /mcp URL exactly)
curl -s https://stage.monroecountyemcomm.org/.well-known/oauth-authorization-server | jq .issuer
curl -si https://stage.monroecountyemcomm.org/mcp -X POST -H 'Content-Type: application/json' -d '{}' | head -3
#  => HTTP/2 401 with WWW-Authenticate: Bearer resource_metadata="…"
```

Optional tuning: `MC_EMCOMM_MCP_ACCESS_TOKEN_TTL` (900 s),
`MC_EMCOMM_MCP_REFRESH_TOKEN_TTL` (30 days), `MC_EMCOMM_MCP_AUTH_CODE_TTL`
(60 s), `MC_EMCOMM_MCP_RATE_LIMIT` (120 requests per minute per token and per
IP). Rotating the static client secret means editing the file and restarting
`app` again; Claude connections that used the old secret must be reconnected.
Revoking one member's access is done from the site by deactivating the
membership (their tokens lose every scope on the next refresh and every tool
call re-checks the live role) or, immediately, from the release:

```sh
sprite exec -s mc-emcomm-stage -- sudo sh -c 'set -a; . /etc/mc-emcomm/app.env; set +a; /opt/mc-emcomm/_build/prod/rel/mc_emcomm/bin/mc_emcomm eval '\''McEmcomm.Repo.update_all(McEmcomm.OAuth.Token, set: [revoked_at: DateTime.utc_now(:second)])'\'''
```

which revokes every connector token for every member (each reconnects through
consent). Turning the connector off (`MC_EMCOMM_MCP_ENABLED=false`) makes every
route 404 without touching stored tokens.
