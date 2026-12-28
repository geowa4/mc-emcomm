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

`deploy/do/provision.sh` creates everything in the table above except the tunnel
and the Resend domain, and runs `bootstrap.sh` on the droplet. Its header lists
the requirements and variables. It finds resources by name and reuses them, and
never overwrites an existing `/etc/mc-emcomm/app.env`. The procedure is the
`provision-stage` skill, `.claude/skills/provision-stage/SKILL.md`.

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
--no-header`. Trusted sources are the network control: only the droplet is listed.
`provision.sh` sets them on every run.

The extensions are enabled by `provision.sh` as the admin user (`doadmin`),
because the application user is not a superuser on a managed cluster. The
migrations then find them already present.

### Toolchain pins

`mise.toml` is the source of the Erlang and Elixir versions. CI and the stage
scripts repeat them, and `test/project/pipeline_test.exs` fails until all agree.
After bumping them, reinstall the toolchain on the droplet before deploying (the
`provision-stage` skill).

### Delivering a release

The procedure (checks, deploy, verification, retry, rollback) is the
`deploy-stage` skill, `.claude/skills/deploy-stage/SKILL.md`.
`deploy/do/git-push.sh HOST [REF]` is the only delivery path. It creates the bare
repository, installs the post-receive hook that runs `deploy/do/deploy.sh` as
root, and re-creates the local Git remote `do-stage`.

`deploy.sh` appends missing defaults to `/etc/mc-emcomm/app.env` and never
overwrites a value, except `GIT_SHA`. On a new droplet that leaves placeholders
for `RESEND_API_KEY`, `RESEND_WEBHOOK_SECRET` and `MAIL_FROM` unless
`provision.sh` was given them; replace them by hand (see Resend).

It also creates the Erlang cookie, `/root/.erlang.cookie`, if there is none. The
release reads it from that file, so `bin/mc_emcomm` must run as root with
`HOME=/root`. `mix release` removes the cookie argument from the start script,
because `ps` and `systemctl status` would show it.

### Systemd units

| Unit | Source | Purpose |
| --- | --- | --- |
| `app.service` | `deploy/do/app.service` | Runs the release (`bin/server`) as root from `/opt/mc-emcomm`, env from `/etc/mc-emcomm/app.env`. Always restarts when it exits (`Restart=always`), starts on boot. Installed by `deploy.sh`. |
| `cloudflared-stage.service` | `deploy/do/cloudflared-stage.service` | Runs `cloudflared tunnel --no-autoupdate run` with `TUNNEL_TOKEN` from `/etc/cloudflared/stage.env`. Always restarts when it exits (`Restart=always`), starts on boot. Installed by `deploy.sh` once the token file exists. |

There is no local PostgreSQL service: the database is the managed cluster.
Inspect with `systemctl status app cloudflared-stage` and
`journalctl -u app -n 200 --no-pager`.

### Cloudflare Tunnel and DNS

The stage host is served through a Cloudflare Tunnel, so the droplet exposes no
public web port (the firewall allows SSH only).

The tunnel is `mc-emcomm-stage`. Its public hostname, with service
`http://localhost:4000` (the app's `PORT`), is configured on the tunnel in
Cloudflare, not in a local file, because the unit runs with a token. DNS is a
proxied CNAME from `stage` to `<tunnel-id>.cfargotunnel.com`, never an A record
to the droplet. Creating or repairing these, and changing the public host, are in
the `provision-stage` skill.

Canonical URLs, the sitemap and account-email links are built from
`PHX_HOST`. Asset QR codes and sighting links use `MC_EMCOMM_QR_BASE_URL`, and
the bucket's CORS origin is `APP_HOST` from `provision.sh`.

### Spaces (file storage)

Uploads go to the private Space named by `BUCKET_NAME`, through the S3-compatible
API: `AWS_ENDPOINT_URL_S3` (`https://nyc3.digitaloceanspaces.com`),
`AWS_REGION` (`nyc3`), `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`. The key is
scoped read/write to that one bucket; the bucket is private and is never served
directly. Rotate the key with the `rotate-stage-secrets` skill.

**Browser uploads need CORS.** Members' browsers POST files straight to the
Space using a presigned form the app signs (`LiveView` `external:` uploads;
size capped at 8 MB by the signed policy). That request is cross-site, so the
bucket carries a CORS rule allowing `POST`, `GET` and `HEAD` from
`https://stage.monroecountyemcomm.org` only. `deploy/do/provision.sh` sets it
on a new Space. The app's key cannot change it; the `provision-stage` skill
checks and repairs it.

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
leaves. Replace the values with the `rotate-stage-secrets` skill, which restarts
the app.

### Operating the stage instance

- Deploy or roll back: the `deploy-stage` skill. Nothing else deploys.
- Secrets: the `rotate-stage-secrets` skill. For any other setting, edit
  `/etc/mc-emcomm/app.env` on the droplet, then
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

To run SQL on stage, use the `stage-database` skill.

### Accounts

Creating the first administrator, promoting a later one, resetting two-factor
authentication, and revoking connector tokens are the `stage-accounts` skill,
`.claude/skills/stage-accounts/SKILL.md`. Nothing in the deploy path seeds an
administrator.

### Rotating the database credential

The application's database password lives only in `DATABASE_URL` inside
`/etc/mc-emcomm/app.env`. Rotate it, or the `doadmin` password, with the
`rotate-stage-secrets` skill, `.claude/skills/rotate-stage-secrets/SKILL.md`,
which never shows the value. The CA certificate changes only if the cluster is
rebuilt; refresh it with
`doctl databases get-ca <cluster-id> --format Certificate --no-header` into
`/etc/mc-emcomm/ca-certificate.crt`.

### Backups, upgrades, and starting over

DigitalOcean backs the managed cluster up daily and keeps seven days, with
point-in-time recovery inside that window. Nothing in this repository schedules
backups, and Spaces objects are not backed up. Restoring, cutting over, dumping,
upgrading the major version, and starting the database over are the
`stage-database` skill, `.claude/skills/stage-database/SKILL.md`.

### Rebuilding the droplet

The droplet holds no data that is not elsewhere (database and Spaces are
managed). Replacing it is part of the `provision-stage` skill. Stage is down from
the moment the new droplet becomes the database's only trusted source until the
first deploy to it.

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

A pre-registered client for Claude's "Advanced settings" path is optional; create
it or replace its secret with the `rotate-stage-secrets` skill.

Optional tuning: `MC_EMCOMM_MCP_ACCESS_TOKEN_TTL` (900 s),
`MC_EMCOMM_MCP_REFRESH_TOKEN_TTL` (30 days), `MC_EMCOMM_MCP_AUTH_CODE_TTL`
(60 s), `MC_EMCOMM_MCP_RATE_LIMIT` (120 requests per minute per token and per
IP).

Revoking connector tokens, for one member or for everyone, is in the
`stage-accounts` skill.
