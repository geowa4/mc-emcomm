---
name: provision-stage
description: Create or rebuild the infrastructure under the stage instance. Provision the droplet, database, and Space from nothing, replace the droplet, set up the Cloudflare Tunnel and DNS, repair the bucket's CORS rule when browser uploads fail, reinstall Erlang and Elixir after a version bump, or change the public host name.
---

# Provision stage

`deploy/do/provision.sh` creates the DigitalOcean resources and
`deploy/do/bootstrap.sh`, which it runs on the droplet, installs the toolchain.
Read their header comments for what they create and which variables they accept.
DEPLOY.md lists the resources and where each file lives. Deploying is the
`deploy-stage` skill.

Droplets, clusters, and Spaces cost money, and one run can cut stage off from its
database. **Get the user's confirmation** before a run, naming the droplet,
cluster, and bucket it will create or reuse, and again before deleting anything.

## Look first

```sh
doctl compute droplet list --format ID,Name,PublicIPv4
doctl databases list --format ID,Name,Version,Status
doctl databases firewalls list <cluster id>             # trusted sources
doctl compute firewall list --format ID,Name,DropletIDs
doctl spaces keys list --format Name,Grants
doctl compute ssh-key list
```

Resources are found by name, so a name decides between reuse and creation:

| Variable | Default | If wrong |
| --- | --- | --- |
| argument `NAME` | `mc-emcomm-stage` | Another name creates a droplet |
| `DB_CLUSTER` | `NAME-db` | A second, empty cluster |
| `BUCKET_NAME` | `NAME` | A second, empty Space |
| `SSH_KEY` | none, required | A droplet you cannot log in to |

`SSH_KEY` is a registered key whose private half this machine's `ssh` offers. To
find the one the current droplet accepts, run `ssh -v root@HOST true` and look for
"Server accepts key".

**Every run makes its droplet the database's only trusted source**, whatever else
it reuses. Never run it for a trial droplet against the live cluster.

## Secrets

Values must not appear in a command, its output, or the conversation. That
includes commands the user types with `!`.

- **Rebuilding**: supply none. `scripts/copy-stage-env.sh` moves them between the
  droplets.
- **`TUNNEL_TOKEN`**: capture it from `cf`, as below, without printing it.
- **`RESEND_API_KEY`, `RESEND_WEBHOOK_SECRET`, `MAIL_FROM`**: ask the user to
  write them to a file, in a terminal of their own:

  ```sh
  mkdir -p ~/.config/mc-emcomm && (umask 077; ${EDITOR:-nano} ~/.config/mc-emcomm/stage.env)
  # RESEND_API_KEY='...'     one NAME='value' per line
  ```

  Check the names only, with
  `grep -oE '^[A-Z_]+=' ~/.config/mc-emcomm/stage.env`. Never read the file. If
  its values are 1Password references (`op://vault/item/field`), run the script
  under `op run --env-file=~/.config/mc-emcomm/stage.env --` instead of sourcing
  it. `MAIL_FROM` is a bare address (DEPLOY.md § Resend). An unset value is left
  out, and the first deploy writes a placeholder for it.

## Provision from nothing

1. Create the tunnel (below).
2. Run the script from the repository root, in the background; the cluster alone
   takes several minutes:

   ```sh
   (set -a; . ~/.config/mc-emcomm/stage.env; set +a
    TUNNEL_TOKEN=$(cf tunnels token get <tunnel id> 2>/dev/null | jq -er .) \
    SSH_KEY=<id> deploy/do/provision.sh)
   ```

3. Check the result (below), then use `deploy-stage` for the first deploy and
   `stage-accounts` for the first administrator.
4. Ask the user to delete the secrets file, and to confirm in the Resend
   dashboard that the domain is verified and the webhook points at
   `https://<host>/webhooks/resend`.

### Check the result

- `doctl compute firewall list` shows the droplet's ID on its firewall. **A
  firewall that already existed is reused but not attached to a new droplet**,
  which would leave every port open, including the private metrics port. Fix it
  before deploying:
  `doctl compute firewall add-droplets <firewall id> --droplet-ids <droplet id>`.
- `doctl databases firewalls list <cluster id>` shows that droplet alone.
- `doctl spaces keys list --format Name,Grants` shows no `NAME-admin`.
- `ssh root@HOST "cut -d= -f1 /etc/mc-emcomm/app.env"` lists `DATABASE_URL`,
  `DATABASE_CA_CERT_FILE`, `BUCKET_NAME`, and the four `AWS_*` names.

### If the script fails partway

Fix the cause and run it again with the same names. First look at the Spaces
keys: a failure while the bucket is set up leaves `NAME-admin`, a **full-access**
key, and a later one leaves a `NAME-app` key that no `app.env` uses. Delete those
from the failed run (`doctl spaces keys delete <access key>`), but not a
`NAME-app` that a running droplet uses.

Once `app.env` exists, a run no longer touches the Space, CORS, extensions, or
`app.env`. Change those directly.

## Rebuild the droplet

The database and the Space hold all the data, so the droplet can be replaced.
**Stage goes down** soon after the script starts, when the old droplet loses the
database, and stays down through the bootstrap and the first deploy. Say so when
you ask for confirmation, and first make sure `mix prepush` passes on the commit
to deploy: a failure in the pre-push hook would lengthen the outage.

```sh
NAME=mc-emcomm-stage-2     # a name no droplet has; an existing one is reused
OLDHOST=$(doctl compute droplet get mc-emcomm-stage --format PublicIPv4 --no-header)

DB_CLUSTER=mc-emcomm-stage-db BUCKET_NAME=mc-emcomm-stage \
  SSH_KEY=<id> deploy/do/provision.sh "$NAME"

NEWHOST=$(doctl compute droplet get "$NAME" --format PublicIPv4 --no-header)
.claude/skills/provision-stage/scripts/copy-stage-env.sh "$OLDHOST" "$NEWHOST"
ssh root@"$OLDHOST" systemctl stop cloudflared-stage app
```

`copy-stage-env.sh` must run before the first deploy. It carries over the tunnel
token, the Resend values, `SECRET_KEY_BASE` (so members stay signed in), and any
optional setting. If the old droplet is gone, supply the secrets as for a new
stage. Stop the old tunnel before the new one starts, or Cloudflare sends
requests to both.

Check the result as above, then deploy with `deploy-stage`, using `$NEWHOST` as its
`HOST`: the name lookup in that skill still finds the old droplet.

**To abandon the rebuild**, give the database back to the old droplet and restart
it. Migrations from a deploy to the new one are not undone.

```sh
doctl databases firewalls replace <cluster id> --rule droplet:<old droplet id>
ssh root@"$OLDHOST" systemctl start app cloudflared-stage
```

When the new droplet has passed every `deploy-stage` check, and the user confirms
each deletion:

1. Attach the original firewall to the new droplet
   (`doctl compute firewall add-droplets <mc-emcomm-stage-fw id> --droplet-ids <new id>`),
   then delete the new `NAME-fw`.
2. Delete the old droplet by ID, then rename the new one so that name lookups
   find it:
   `doctl compute droplet-action rename <new id> --droplet-name mc-emcomm-stage --wait`.
3. Delete the old Spaces key. First match its access key ID to the old droplet,
   not the new one: `ssh root@HOST "grep ^AWS_ACCESS_KEY_ID= /etc/mc-emcomm/app.env"`
   (an ID, not a secret).

## Cloudflare Tunnel and DNS

The tunnel is the only way in. Its hostname is set on the tunnel in Cloudflare,
not in a file on the droplet, because the unit runs with a token. The `cf` CLI
from `mise.toml` can do all of this. Only `cf auth login` needs the user, in a
browser. The dashboard equivalent is Zero Trust → Networks → Tunnels.

`cf` prints result counts on stderr, so drop that before `jq`. Each writing
command takes `--dry-run`; show the user its output before running it for real.

```sh
cf tunnels list 2>/dev/null | jq -r '.[] | [.id, .name, .status] | @tsv'
cf tunnels config get <tunnel id> 2>/dev/null | jq '[.. | objects | select(has("ingress"))][0].ingress'
cf dns records list -z monroecountyemcomm.org --name <host> 2>/dev/null | jq '.[] | {type, content, proxied}'

cf tunnels create --name mc-emcomm-stage --config-source cloudflare
# Replaces the whole list: keep the other hostnames, and the catch-all last.
cf tunnels config update <tunnel id> --tunnel-config-ingress \
  '[{"hostname":"<host>","service":"http://localhost:4000"},{"service":"http_status:404"}]'
# The CLI does not add the DNS record. Never an A record to the droplet.
cf dns records create -z monroecountyemcomm.org \
  --body '{"type":"CNAME","name":"<host>","content":"<tunnel id>.cfargotunnel.com","proxied":true}'
```

To put a token on an existing droplet:

```sh
cf tunnels token get <tunnel id> 2>/dev/null | jq -er '"TUNNEL_TOKEN=" + .' |
  ssh root@"$HOST" 'umask 077; install -d -m 0700 /etc/cloudflared; cat > /etc/cloudflared/stage.env'
```

If `cloudflared-stage` is already installed, restart it. Otherwise the next
deploy installs it; to avoid a deploy, run `deploy.sh` on the droplet as
`deploy-stage` describes. Then `cf tunnels list` shows `healthy` and the site
answers.

## Bucket CORS

Browsers upload straight to the Space, so it must allow the site's origin. Check
it when uploads fail in the browser while the rest of the site works:

```sh
curl -si -X OPTIONS https://mc-emcomm-stage.nyc3.digitaloceanspaces.com/ \
  -H 'Origin: https://stage.monroecountyemcomm.org' \
  -H 'Access-Control-Request-Method: POST' | grep -iE '^HTTP|access-control'
```

Expect 200 with the origin echoed back. Any other origin gets 403. To set the
rule, after the user confirms:

```sh
.claude/skills/provision-stage/scripts/set-bucket-cors.sh [BUCKET] [ORIGIN]
```

It uses a temporary full-access key and deletes it even when a step fails. If it
warns that it could not, delete the key at once. The rule allows one origin only.

## New Erlang or Elixir version

`mise.toml`, CI, `bootstrap.sh`, and `deploy.sh` must agree;
`test/project/pipeline_test.exs` fails until they do. `bootstrap.sh` downloads
prebuilt archives, so check that both exist before bumping:

```sh
curl -sI https://builds.hex.pm/builds/otp/ubuntu-24.04/OTP-<erlang>.tar.gz | head -1
curl -sI https://builds.hex.pm/builds/elixir/v<elixir>.zip | head -1      # e.g. 1.20.5-otp-29
```

Then, before deploying the bump:

```sh
ssh root@"$HOST" bash -s < deploy/do/bootstrap.sh
```

This does not affect the running app: its release carries its own Erlang. Versions
install side by side. Keep the previous one, because rolling back needs it.

## Change the public host

Agree the timing with the user: everyone must sign in again, every Claude
connection must be set up again, and **QR labels already printed keep pointing at
the old host**.

1. Add the new hostname to the tunnel and DNS, keeping the old one.
2. On the droplet, set `PHX_HOST` and `MC_EMCOMM_QR_BASE_URL` in
   `/etc/mc-emcomm/app.env`. They must name the same origin (SPEC.md §16). If
   `MC_EMCOMM_MCP_RESOURCE_URL` or `MC_EMCOMM_OAUTH_ISSUER` is set there, change it
   too. Restart `app`.
3. Point the bucket's CORS rule at the new origin with the script above.
4. Ask the user to change the webhook URL in the Resend dashboard.
5. Update the repository: the defaults in `deploy/do/deploy.sh` and
   `provision.sh`, and every other hit of `git grep -n '<old host>'` outside the
   generated `openwiki/` and `docs/`.
6. Verify as in `deploy-stage`, with the new host.
7. Have the old hostname redirect to the new one, keeping the path, for as long as
   old QR labels are in use. This is a Cloudflare redirect rule.

`APP_HOST` for `provision.sh` sets only the CORS origin. For a new stage on
another host, also write `PHX_HOST` and `MC_EMCOMM_QR_BASE_URL` to `app.env` before
the first deploy, which otherwise writes the current host.
