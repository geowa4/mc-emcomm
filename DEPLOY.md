# DEPLOY.md

Operator reference: how to stand up, configure, and look after the stage
instance of this application on DigitalOcean, and how to operate it. Nothing
here is needed to contribute code; that reference is CONTRIBUTING.md, whose
Deployment section lists the environment variables, and whose Database &
migrations section covers the constraint that migrations run before the
restart, while the old release is still serving.

This document names environment variables and files but never their values.
Keep keys, tokens, passwords, and credentialed connection strings out of the
repository, out of this file, and out of shared logs.

## Stage deployment (DigitalOcean)

The stage instance runs on a DigitalOcean droplet at
**https://stage.monroecountyemcomm.org**, with managed PostgreSQL, a Spaces
bucket for files, Resend for email, and a Cloudflare Tunnel as the only way in.
Deployment is **manual only**: nothing deploys on push or on a schedule. An
operator pushes the commit to the droplet's bare Git repository, which builds
and deploys it on receipt (see "Delivering a release").

| Resource | Spec |
| --- | --- |
| Droplet | `mc-emcomm-stage`, `s-1vcpu-1gb`, 25 GB disk, Ubuntu 24.04, region `nyc3`, tags `mc-emcomm`, `stage` |
| Managed PostgreSQL | `mc-emcomm-stage-db`, PostgreSQL 18, `db-s-1vcpu-1gb`, 10 GiB, 1 node, same region and VPC |
| Database / user | database `mc_emcomm_stage`, application user `mc_emcomm` (owner of the database) |
| Extensions | `citext`, `postgis` (enabled in `mc_emcomm_stage`) |
| Spaces | private bucket `mc-emcomm-stage` in `nyc3`, endpoint `https://nyc3.digitaloceanspaces.com`, one read/write key scoped to that bucket |
| Cloud firewall | `mc-emcomm-stage-fw`: inbound SSH only; all outbound |
| Email | Resend, sending domain `monroecountyemcomm.org` |
| Ingress | Cloudflare Tunnel `mc-emcomm-stage` → `http://localhost:4000` |

Exact IDs and the record of what was created live outside the repository
(`doctl compute droplet list`, `doctl databases list`, `doctl spaces keys list`
show them).

| Piece | Where it lives |
| --- | --- |
| Provisioning (operator machine, `doctl`) | `deploy/do/provision.sh` |
| Droplet bootstrap (runs on the droplet over SSH) | `deploy/do/bootstrap.sh`, called by `provision.sh` |
| Git delivery | `deploy/do/git-push.sh HOST` (creates the bare repo, installs the hook) |
| Deploy | `deploy/do/deploy.sh`, run by the post-receive hook as root |
| App unit | `deploy/do/app.service` → `app.service` |
| Tunnel unit | `deploy/do/cloudflared-stage.service` → `cloudflared-stage.service` |

On the droplet: app environment `/etc/mc-emcomm/app.env` (root, `0600`),
database CA certificate `/etc/mc-emcomm/ca-certificate.crt`, tunnel token
`/etc/cloudflared/stage.env` (root, `0600`), code in `/opt/mc-emcomm`, bare
repository `/root/mc-emcomm.git`.

### Provisioning

Requirements on the operator machine: `doctl` (authenticated with a token that
can manage droplets, databases, firewalls and Spaces keys), `jq`, the `aws` CLI
(to create the Space through its S3 API, since `doctl` cannot create
buckets), `ssh`, and `git`. The script checks for `doctl`, `jq`, `aws` and
`ssh` before it creates anything. The droplet is created with an SSH key already
registered in your account (`doctl compute ssh-key list`). From the repository
root:

```sh
SSH_KEY=<ssh-key fingerprint or id> deploy/do/provision.sh [NAME]   # default mc-emcomm-stage
```

Optional environment variables (set them in your shell; names only here):
`DROPLET_NAME` (the default `NAME` when no argument is given), `DO_REGION`
(default `nyc3`), `BUCKET_NAME` (default `NAME`), `DB_CLUSTER` (default
`NAME-db`), `APP_HOST` (default `stage.monroecountyemcomm.org`; the bucket's
CORS origin), `TUNNEL_TOKEN`, `RESEND_API_KEY`, `RESEND_WEBHOOK_SECRET`,
`MAIL_FROM`. If a value is unset it is simply not written, so you can add it to
`app.env` afterwards.

The script is idempotent: resources are found by name and reused, and an
existing `/etc/mc-emcomm/app.env` is never overwritten. It:

1. Creates the droplet (`s-1vcpu-1gb`, `ubuntu-24-04-x64`, monitoring on) and a
   cloud firewall that allows inbound SSH only. The tunnel is outbound, so the
   droplet needs no public web port.
2. Creates the managed PostgreSQL 18 cluster (`db-s-1vcpu-1gb`, 10240 MiB, one
   node) and waits for it.
3. Sets the database's **trusted sources** to the droplet alone
   (`doctl databases firewalls replace ... --rule droplet:<id>`). Nothing else,
   including your workstation, can connect.
4. Creates database `mc_emcomm_stage` and user `mc_emcomm`.
5. Bootstraps the droplet (`bootstrap.sh`): 2 GB swap (the droplet has 1 GB of
   RAM and builds the release itself), build tools, the PostgreSQL client
   (`psql`), the pinned Erlang/Elixir, and `cloudflared`.

Steps 6–8 run only on a first run, when the droplet has no `app.env` yet;
re-running `provision.sh` later skips them.

6. Creates the private Space (or reuses one of that name) with a short-lived
   full-access key that it then deletes, sets the bucket's CORS origin to
   `https://APP_HOST`, and creates a separate key, `NAME-app`, scoped
   read/write to that one bucket for the app.
7. Over SSH from the droplet (the only trusted source), enables the
   `citext` and `postgis` extensions in `mc_emcomm_stage`, grants
   `mc_emcomm` to `doadmin`, makes `mc_emcomm` the database owner, and installs
   the cluster CA certificate. The admin connection string travels over SSH
   stdin, never as a command-line argument.
8. Writes `/etc/mc-emcomm/app.env` with `DATABASE_URL` (the private-network
   host, as the `mc_emcomm` user), `DATABASE_CA_CERT_FILE`, `BUCKET_NAME`,
   `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_REGION`,
   `AWS_ENDPOINT_URL_S3`, and any of `RESEND_API_KEY`,
   `RESEND_WEBHOOK_SECRET`, `MAIL_FROM` you exported. Secrets are piped over
   SSH and are not printed or stored locally.
9. If `TUNNEL_TOKEN` is set, writes `/etc/cloudflared/stage.env`.

It ends by printing the next command, `deploy/do/git-push.sh <host>`.

To create the same things by hand, the equivalent `doctl` calls are
`doctl compute droplet create`, `doctl databases create ... --engine pg
--version 18 --size db-s-1vcpu-1gb --num-nodes 1 --storage-size-mib 10240`,
`doctl databases firewalls replace`, `doctl databases db create`,
`doctl databases user create`, `doctl spaces keys create`, and
`CREATE EXTENSION citext; CREATE EXTENSION postgis;` as the admin user.

### Database access and TLS

DigitalOcean managed PostgreSQL requires TLS and listens on port 25060. The
app reads two variables in `config/runtime.exs`:

- `DATABASE_URL`: `ecto://USER:PASSWORD@PRIVATE_HOST:25060/mc_emcomm_stage`,
  with no `?sslmode=` (Ecto ignores it). Use the cluster's **private** host,
  reachable inside the VPC; the public host is not needed.
- `DATABASE_CA_CERT_FILE`: path to the cluster CA certificate
  (`/etc/mc-emcomm/ca-certificate.crt`). With it set, the app verifies the
  server certificate (`verify_peer`). `DATABASE_SSL=true` enables TLS without a
  CA file and is only a fallback.

Fetch the CA with `doctl databases get-ca <cluster-id> --format Certificate
--no-header`. Trusted sources are the network control: only the droplet is
listed. If you rebuild the droplet, update them
(`doctl databases firewalls replace <cluster-id> --rule droplet:<new-id>`).

The extensions are enabled by `provision.sh` as the admin user (`doadmin`),
because the application user is not a superuser on a managed cluster. The
migrations then find them already present.

### Toolchain pins

The versions are pinned in four places that must agree:

- `mise.toml`: `erlang = "29.2"`, `elixir = "1.20.5-otp-29"`, for local
  development.
- `.github/workflows/ci.yml`: `otp-version` and `elixir-version` for
  `erlef/setup-beam` (CI does not read `mise.toml`).
- `deploy/do/bootstrap.sh` and `deploy/do/deploy.sh`: `ERLANG_VERSION` and
  `ELIXIR_VERSION` (overridable by environment variable). Bootstrap installs
  exactly those prebuilt versions and `deploy.sh` puts them first on `PATH`.
- `Dockerfile`: `ELIXIR_VERSION` and `OTP_VERSION`. The stage deploy does not
  use the Dockerfile; keep it in step so it still builds.

When you bump the pin, change all four in the same commit, then re-run `bootstrap.sh` on the droplet (`ssh root@HOST bash -s <
deploy/do/bootstrap.sh`).

### Delivering a release

`git-push.sh` is the only delivery path:

```sh
deploy/do/git-push.sh HOST [REF]
```

- `HOST` is the droplet's address
  (`doctl compute droplet get mc-emcomm-stage --format PublicIPv4 --no-header`).
  You need root SSH access; the bare repository lives in `/root` and
  `deploy.sh` runs as root.
- `REF` defaults to `HEAD`. It is pushed to the branch named by `DEPLOY_BRANCH`
  (default `trunk`); set `DEPLOY_BRANCH` to deploy another branch. The hook is
  installed for that one branch, so only a push to it deploys. Pushing any
  other branch stores it without deploying.
- Every run makes sure `/root/mc-emcomm.git` (bare) and `/opt/mc-emcomm`
  exist, rewrites the post-receive hook, and re-creates the Git remote named
  `do-stage` in your local clone.

The hook checks the pushed commit out into `/opt/mc-emcomm` and runs
`deploy/do/deploy.sh` as root with `GIT_SHA` set. `deploy.sh` is idempotent and
does, in order:

- Appends missing defaults to `/etc/mc-emcomm/app.env` without overwriting any
  existing value: `MIX_ENV=prod`, `PHX_SERVER=true`,
  `PHX_HOST=stage.monroecountyemcomm.org`, `PORT=4000`, a generated
  `SECRET_KEY_BASE`, `MC_EMCOMM_QR_BASE_URL`, and placeholders for
  `RESEND_API_KEY`, `RESEND_WEBHOOK_SECRET` and `MAIL_FROM`. Placeholders must be
  replaced by hand (see Resend).
- Refuses to continue if `DATABASE_URL`, `BUCKET_NAME`, `AWS_ACCESS_KEY_ID`,
  `AWS_SECRET_ACCESS_KEY` or `AWS_ENDPOINT_URL_S3` is missing (run
  `provision.sh`).
- Builds the release: `mix deps.get --only prod`, `mix compile`,
  `mix assets.deploy`, `mix release --overwrite`.
- Runs the migrator, `_build/prod/rel/mc_emcomm/bin/migrate`.
- Records `GIT_SHA` in `app.env` for `/healthz/version`. A manual run of
  `deploy.sh` without `GIT_SHA` keeps the recorded value.
- Installs `app.service`, reloads systemd, enables and restarts it. If
  `/etc/cloudflared/stage.env` exists it also installs, enables and restarts
  `cloudflared-stage.service`.

If the build or migration fails, `deploy.sh` exits non-zero: the running
service is not restarted and `GIT_SHA` is not updated. A migration failure
comes after `mix release --overwrite`, though, so the release on disk is
already the new code; if the app restarts for any other reason (a crash or a
reboot) before you fix it, it runs that new release against the unmigrated
schema. Read the output of `git push`, fix the cause, and push again promptly.

Confirm a deploy:

```sh
curl -s https://stage.monroecountyemcomm.org/healthz/version   # => {"version":"<sha>"}
curl -s https://stage.monroecountyemcomm.org/healthz/ready     # => ready
```

### Systemd units

| Unit | Source | Purpose |
| --- | --- | --- |
| `app.service` | `deploy/do/app.service` | Runs the release (`bin/server`) as root from `/opt/mc-emcomm`, env from `/etc/mc-emcomm/app.env`. Always restarts when it exits (`Restart=always`), starts on boot. Installed by `deploy.sh`. |
| `cloudflared-stage.service` | `deploy/do/cloudflared-stage.service` | Runs `cloudflared tunnel run` with `TUNNEL_TOKEN` from `/etc/cloudflared/stage.env`. Always restarts when it exits (`Restart=always`), starts on boot. Installed by `deploy.sh` once the token file exists. |

There is no local PostgreSQL service: the database is the managed cluster.
Inspect with `systemctl status app cloudflared-stage` and
`journalctl -u app -n 200 --no-pager`.

### Cloudflare Tunnel and DNS

The stage host is served through a Cloudflare Tunnel, so the droplet exposes no
public web port (the firewall allows SSH only).

1. In Cloudflare (Zero Trust → Networks → Tunnels) create, or reuse, a tunnel
   named `mc-emcomm-stage` (connector `cloudflared`). Put its token on the
   droplet as `TUNNEL_TOKEN=<token>` in `/etc/cloudflared/stage.env` (root,
   `0600`), either by exporting `TUNNEL_TOKEN` when running `provision.sh` or by
   writing the file over SSH. Never commit it.
2. Give the tunnel a public hostname: subdomain `stage`, domain
   `monroecountyemcomm.org`, service `http://localhost:4000` (the app's `PORT`).
   Configure ingress on the tunnel, not in a local config file, because the
   unit runs with a token.
3. DNS: adding the public hostname normally creates a proxied CNAME from
   `stage` to `<tunnel-id>.cfargotunnel.com`. If it is missing, create it by
   hand. Do not add an A record to the droplet: the tunnel is the origin.
4. Run `deploy/do/deploy.sh` (or push a release) so the unit is installed and
   started, then confirm the tunnel is healthy in the dashboard and
   `curl -sI https://stage.monroecountyemcomm.org/` returns the site.

If you move the tunnel from another host, stop the old connector first.

Canonical URLs, the sitemap and account-email links are built from
`PHX_HOST`. Asset QR codes and sighting links use `MC_EMCOMM_QR_BASE_URL`, and
the bucket's CORS origin is `APP_HOST` from `provision.sh`; if the host ever
changes, update all three.

### Spaces (file storage)

Uploads go to the private Space named by `BUCKET_NAME`, through the S3-compatible
API: `AWS_ENDPOINT_URL_S3` (`https://nyc3.digitaloceanspaces.com`),
`AWS_REGION` (`nyc3`), `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`. The key is
scoped read/write to that one bucket; the bucket is private and is never served
directly. Rotate by creating a new key
(`doctl spaces keys create mc-emcomm-stage-app --grants
"bucket=mc-emcomm-stage;permission=readwrite"`), updating the two variables in
`app.env`, restarting `app`, and deleting the old key
(`doctl spaces keys delete <access-key-id>`).

**Browser uploads need CORS.** Members' browsers POST files straight to the
Space using a presigned form the app signs (`LiveView` `external:` uploads;
size capped at 8 MB by the signed policy). That request is cross-site, so the
bucket carries a CORS rule allowing `POST`, `GET` and `HEAD` from
`https://stage.monroecountyemcomm.org` only. `deploy/do/provision.sh` sets it
on a new Space. The Spaces key the app uses (bucket-scoped) cannot change CORS,
so to set or repair it use a short-lived full-access key:

```sh
k=$(doctl spaces keys create cors-tmp --grants 'bucket=;permission=fullaccess' -o json --show)
id=$(jq -r '[.. | objects | select(has("access_key"))][0].access_key' <<<"$k")
sec=$(jq -r '[.. | objects | select(has("access_key"))][0] | (.secret_key // .secret)' <<<"$k")
cat > /tmp/cors.json <<'JSON'
{"CORSRules":[{"AllowedOrigins":["https://stage.monroecountyemcomm.org"],
 "AllowedMethods":["POST","GET","HEAD"],"AllowedHeaders":["*"],
 "ExposeHeaders":["ETag"],"MaxAgeSeconds":3000}]}
JSON
AWS_ACCESS_KEY_ID=$id AWS_SECRET_ACCESS_KEY=$sec aws s3api put-bucket-cors \
  --bucket mc-emcomm-stage --cors-configuration file:///tmp/cors.json \
  --endpoint-url https://nyc3.digitaloceanspaces.com --region nyc3
doctl spaces keys delete "$id" <<<y; unset k id sec; rm /tmp/cors.json
```

Check it with a preflight; the allowed origin is echoed back and any other
origin gets 403:

```sh
curl -si -X OPTIONS https://mc-emcomm-stage.nyc3.digitaloceanspaces.com/ \
  -H 'Origin: https://stage.monroecountyemcomm.org' \
  -H 'Access-Control-Request-Method: POST' | grep -i '^HTTP\|access-control'
```

### Resend (email)

Outbound mail and the inbound webhook use these `app.env` variables:

- `RESEND_API_KEY`: API key with sending access.
- `MAIL_FROM`: sender address, which must be on the verified domain
  `monroecountyemcomm.org`. Give a bare address (`stage@monroecountyemcomm.org`),
  not `Name <addr>`: the app adds the display name itself and Resend rejects
  a doubled one with a 422.
- `RESEND_WEBHOOK_SECRET`: the signing secret (`whsec_...`) of the webhook that
  points at `https://stage.monroecountyemcomm.org/webhooks/resend`
  (CONTRIBUTING.md § Inbound webhooks).

The domain's DNS records (SPF, DKIM, optional DMARC) are published in
Cloudflare and must show as verified in the Resend dashboard before mail
leaves. After editing the values run `systemctl restart app`.

### Operating the stage instance

- Deploy: run `deploy/do/git-push.sh HOST` by hand. Nothing else deploys.
- Roll back: force-push an earlier commit to the deploy branch with
  `git push do-stage +<sha>:refs/heads/trunk` (use the `DEPLOY_BRANCH` you
  deploy, if not `trunk`). The `+` is required because the rollback is not a
  fast-forward. It is a manual, operator-chosen action; mind migrations,
  which are not reversed.
- Secrets: edit `/etc/mc-emcomm/app.env` on the droplet, then
  `ssh root@HOST systemctl restart app`.
- Console: `doctl compute ssh mc-emcomm-stage`.

## Runbook

The commands below run on the droplet as root (`ssh root@HOST`). Use this
prefix, which loads the app's environment before calling the release:

```sh
set -a; . /etc/mc-emcomm/app.env; set +a
/opt/mc-emcomm/_build/prod/rel/mc_emcomm/bin/mc_emcomm eval '<EXPR>'
```

`eval` starts a fresh VM without the application or its Repo, so it suits only
the `McEmcomm.Release` functions, which start the Repo themselves. Anything
else that touches the database runs on the live node with `rpc` in place of
`eval`.

### Database

Migrations are run by `deploy.sh` through `McEmcomm.Release.migrate/0` (the
release migrator, `bin/migrate`). Keep the expand-contract rules in
CONTRIBUTING.md § Database & migrations: the old app keeps running against the
new schema until the deploy finishes.

Open a SQL shell from the droplet (the only trusted source), without putting
the password on a command line:

```sh
set -a; . /etc/mc-emcomm/app.env; set +a
psql "${DATABASE_URL/ecto:/postgres:}?sslmode=verify-full&sslrootcert=$DATABASE_CA_CERT_FILE"
```

### First administrator

Nothing in the deploy path seeds an admin: migrations only create schema, and
`priv/repo/seeds.exs` is dev-only. The first administrator for stage is
**k4gwa@monroecountyemcomm.org**. It was created on the droplet by running
the script below against the *running* node (`rpc`; `eval` boots no Repo). It
registers the user (unconfirmed, no password), creates the member profile,
promotes and approves it, then emails a login link through Resend, which
doubles as the mail smoke test:

```sh
cat > /tmp/admin.exs <<'SCRIPT'
alias McEmcomm.{Accounts, Members}
email = "k4gwa@monroecountyemcomm.org"
user =
  case Accounts.get_user_by_email(email) do
    nil -> {:ok, u} = Accounts.register_user(%{email: email}); u
    u -> u
  end
if is_nil(Members.get_member_by_user_id(user.id)),
  do: {:ok, _} = Members.create_member(%{user_id: user.id, name: "K4GWA", call_sign: "K4GWA"})
McEmcomm.Release.promote_admin(email)
Accounts.deliver_login_instructions(user, &"https://stage.monroecountyemcomm.org/users/log-in/#{&1}")
SCRIPT
set -a; . /etc/mc-emcomm/app.env; set +a
/opt/mc-emcomm/_build/prod/rel/mc_emcomm/bin/mc_emcomm rpc 'Code.eval_file("/tmp/admin.exs"); :ok'
rm /tmp/admin.exs
```

The admin then signs in with the emailed link (using it confirms the address)
and should set a password and enable two-factor authentication. On a database
where the user already registered through the sign-up page and confirmed by
the emailed link, only the promotion is needed:

```sh
set -a; . /etc/mc-emcomm/app.env; set +a
/opt/mc-emcomm/_build/prod/rel/mc_emcomm/bin/mc_emcomm rpc \
  'McEmcomm.Release.promote_admin("k4gwa@monroecountyemcomm.org")'
```

The call is idempotent. Administrators are approved members, so it also
approves the account's member profile (writing an audit row, sending no email)
and refuses an account that has no profile. Deactivating or rejecting a member
removes the flag. Use the same call with another address for later
administrators.

### Resetting two-factor authentication

Users can turn on TOTP two-factor authentication under Account → Manage
two-factor authentication, and receive eight single-use recovery codes when
they do. A member who has lost both their authenticator and every recovery
code cannot log in; verify who you are talking to out of band, then clear
their second factor with `McEmcomm.Release.disable_totp("you@example.org")`
(through the `eval` prefix above).

The call is idempotent. It forgets the TOTP secret and deletes the recovery
codes but leaves existing sessions alone; the member logs in with their
password or a magic link and can re-enroll from settings.

### Rotating the database credential

The application's database password lives only in `DATABASE_URL` inside
`/etc/mc-emcomm/app.env`. To rotate, reset the `mc_emcomm` user's password in
DigitalOcean and put the new connection string in the file:

```sh
# On the operator machine (doctl authenticated); prints the new URI to your
# terminal only. Do not paste it into a shared log.
doctl databases user reset <cluster-id> mc_emcomm
# Masked unless --show. The user's password and the private host:
doctl databases user get <cluster-id> mc_emcomm --show -o json | jq -r '.[0].password'
doctl databases connection <cluster-id> --private -o json | jq -r '.host'
```

(`doctl databases connection` has no `--user` or `--database` flag; it only
describes the `doadmin` connection, so build the app URI yourself and
percent-encode the password.)

On the droplet, edit `DATABASE_URL` in `/etc/mc-emcomm/app.env` to
`ecto://mc_emcomm:<new password>@<private host>:25060/mc_emcomm_stage` (drop any
`?sslmode=` suffix), then `systemctl restart app`. The app is down for the
database from the reset until the restart, so do both back to back. Confirm
`curl -s https://stage.monroecountyemcomm.org/healthz/ready` returns `ready`.
The CA certificate changes only if the cluster is rebuilt; refresh it with
`doctl databases get-ca <cluster-id> --format Certificate --no-header` into
`/etc/mc-emcomm/ca-certificate.crt`. To rotate the admin (`doadmin`)
credential, use `doctl databases user reset <cluster-id> doadmin`; the app does
not use it.

### Backups and restore

DigitalOcean takes automatic daily backups of the managed cluster and keeps
them for seven days, with point-in-time recovery inside that window. Nothing
in this repository schedules backups. Inspect and restore:

```sh
doctl databases backups <cluster-id>                 # available restore points
doctl databases create mc-emcomm-stage-db-restore --engine pg --version 18 \
  --region nyc3 --size db-s-1vcpu-1gb --num-nodes 1 \
  --restore-from-cluster-name mc-emcomm-stage-db \
  --restore-from-timestamp <RFC3339 time>             # new cluster; the original is untouched
```

A restore always makes a **new** cluster. To cut over: add the droplet to its
trusted sources, check `citext` and `postgis` are present, point `DATABASE_URL`
and the CA file at it as in the rotation steps, restart `app`, and delete the
old cluster only when you are sure. For an off-platform copy, run `pg_dump`
from the droplet using the `psql` connection settings above and store the dump
outside the repository; it contains member PII. Spaces objects are not backed
up by DigitalOcean; versioning or a copy to another bucket is a manual choice.

### Upgrading PostgreSQL or starting the database over

`doctl` cannot change a cluster's major version. Upgrade in place from the
control panel (the cluster's **Settings → Upgrade version**) or the API, which
keeps the host, credentials, CA certificate and trusted sources, so
`app.env` does not change. Check the versions offered first:

```sh
doctl databases options versions          # the pg row lists the majors on offer
curl -fsS -X PUT -H "Authorization: Bearer $DIGITALOCEAN_TOKEN" \
  -H 'Content-Type: application/json' -d '{"version": "18"}' \
  https://api.digitalocean.com/v2/databases/<cluster-id>/upgrade
doctl databases get <cluster-id> --format Version,Status   # wait for 18, online
```

Before the app is live, a change to the migration history (such as collapsing
it into one baseline, SPEC.md §7.24) is applied by starting the database over,
which deletes all stage data, including the administrator account. Stop the
app, recreate the database, then redeploy:

```sh
ssh root@HOST systemctl stop app
doctl databases db delete <cluster-id> mc_emcomm_stage --force
doctl databases db create <cluster-id> mc_emcomm_stage
```

Then, from the droplet, enable the extensions and give the database back to
the app user as the admin user (`doadmin`), exactly as `provision.sh` step 7
does: `CREATE EXTENSION citext; CREATE EXTENSION postgis; ALTER DATABASE
mc_emcomm_stage OWNER TO mc_emcomm;` (`GRANT mc_emcomm TO doadmin` survives,
since it belongs to the cluster). Use the `doadmin` connection string from
`doctl databases connection <cluster-id> --private --show --format URI
--no-header` with the path changed to `/mc_emcomm_stage`, fed to `psql` on stdin as `provision.sh` does,
never as a command-line argument. Finally redeploy (`deploy/do/git-push.sh HOST`, or
`/opt/mc-emcomm/deploy/do/deploy.sh` on the droplet), which migrates and
starts the app, and create the first administrator again (above).

### Rebuilding the droplet

The droplet holds no data that is not elsewhere (database and Spaces are
managed). To replace it, provision a new droplet under a new name (an existing
droplet name is reused) but point it at the existing cluster and Space; without
`DB_CLUSTER` and `BUCKET_NAME` the script would create a second, empty cluster
and a second bucket:

```sh
DB_CLUSTER=mc-emcomm-stage-db BUCKET_NAME=mc-emcomm-stage \
  SSH_KEY=<key> TUNNEL_TOKEN=... RESEND_API_KEY=... RESEND_WEBHOOK_SECRET=... MAIL_FROM=... \
  deploy/do/provision.sh NEWNAME
```

This writes a fresh `app.env` on the new droplet that uses the existing
database and a new bucket key, `NEWNAME-app`. It also **replaces the cluster's
trusted sources with the new droplet**, so the old droplet loses database
access at that moment: stage is down until the new one is deployed. Then:

1. Optionally copy `SECRET_KEY_BASE` from the old `app.env` to the new one so
   existing sessions stay valid (otherwise `deploy.sh` generates a new one).
2. Stop the old host: `ssh root@OLDHOST systemctl stop cloudflared-stage app`.
3. Deploy: `deploy/do/git-push.sh NEWHOST`.
4. Delete the old droplet, its firewall (`OLDNAME-fw`) and its Spaces key
   (`OLDNAME-app`).

## MCP connector

The connector is always on. It serves public endpoints on the main listener — `/mcp`,
`/oauth/register`, `/oauth/authorize`, `/oauth/token`, `/oauth/revoke`, and the
two `.well-known` OAuth documents — and nothing on the private metrics port.
The whole thing is stateless: a request is fully described by its bearer
token, headers, and body, and every token, code, and client lives in Postgres
(hashed), so no coordination is needed between requests.
Only the per-minute rate limiter counts in local memory.

It needs no configuration: the resource URL and issuer default to
`https://$PHX_HOST/mcp` and `https://$PHX_HOST`, which `deploy.sh` sets to the
stage host. Set `MC_EMCOMM_MCP_RESOURCE_URL` or `MC_EMCOMM_OAUTH_ISSUER` in
`/etc/mc-emcomm/app.env` only if the public URL differs from `PHX_HOST`.

```sh
# Optional, in /etc/mc-emcomm/app.env (root, 0600): a pre-registered client
# for Claude's "Advanced settings" path. Restart `app` after editing.
#   MC_EMCOMM_MCP_STATIC_CLIENT_ID=<openssl rand -hex 16>
#   MC_EMCOMM_MCP_STATIC_CLIENT_SECRET=<openssl rand -base64 32>

# Verify after a deploy.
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
set -a; . /etc/mc-emcomm/app.env; set +a
/opt/mc-emcomm/_build/prod/rel/mc_emcomm/bin/mc_emcomm rpc \
  'McEmcomm.Repo.update_all(McEmcomm.OAuth.Token, set: [revoked_at: DateTime.utc_now(:second)])'
```

(`rpc` runs on the live node, where the Repo is started; `eval` starts no
Repo.)

which revokes every connector token for every member (each reconnects through
consent).
