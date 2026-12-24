---
name: stage-database
description: Work on the stage PostgreSQL database. Query it, list or restore backups, cut over to a restored cluster, take an off-platform dump, upgrade the PostgreSQL major version, or start the database over. Use for any database task on stage other than rotating its password.
---

# Stage database

A DigitalOcean managed PostgreSQL cluster that accepts connections from the
droplet only. DEPLOY.md § Database access and TLS describes the connection.

The scripts below find the droplet themselves and never print a credential. Do
not run `doctl databases connection` or `user get` with `--show`, `doctl auth
token`, or `cat app.env` on their own: their output would stay in the transcript.

**Ask first.** Cutting over, upgrading, deleting a database, and deleting a
cluster each need the user's confirmation, given for that step with the
cluster's name and id in the question. Approval of one is not approval of the
next.

Rotating the password is the `rotate-stage-secrets` skill.

## Find the cluster

```sh
cd .claude/skills/stage-database/scripts
./cluster.sh          # every PostgreSQL cluster, and which one stage uses
```

Run this first, every time. The account can hold more than one cluster, and the
name changes after a restore. `CLUSTER` below means the id marked
`USED BY STAGE`, unless a step says otherwise.

## Query

```sh
./sql.sh <<'SQL'
SELECT status, count(*) FROM members GROUP BY status;
SQL
```

SQL comes from stdin and runs in read-only transactions with a 30-second limit.
The database holds member PII: select the columns and rows the question needs,
prefer counts, and never `SELECT *` from a table about people.

`./sql.sh --write` commits, in one transaction. Show the user the statement and
get their confirmation. Prefer a function in `McEmcomm.Release` or the site
itself, which keep the audit rows and checks that SQL bypasses. Schema changes
go through migrations only.

## Dump

```sh
./dump.sh ~/stage-$(date +%Y%m%d).dump                     # custom format
podman exec -i mc-emcomm-pg pg_restore --list < FILE | head
```

It runs the development image's `pg_dump` through an SSH tunnel, because the
droplet's client is older than the server and refuses to dump it. It needs
podman running. The file is all of the members' data: it must stay outside the
repository, and the user decides where it is kept and when it is deleted.

## Backups and restore

DigitalOcean backs the cluster up daily and keeps seven days, with
point-in-time recovery inside that window. Files in Spaces are not backed up.

```sh
doctl databases backups CLUSTER
```

A restore creates a **new, billed** cluster and leaves the original alone:

```sh
new=$(doctl databases create mc-emcomm-stage-db-YYYYMMDD --engine pg --version <same major> \
  --region nyc3 --size db-s-1vcpu-1gb --num-nodes 1 --storage-size-mib 10240 \
  --restore-from-cluster-name <name of CLUSTER> \
  --restore-from-timestamp '2026-12-24 11:30:10 +0000 UTC' \
  --wait --format ID --no-header)
droplet=$(doctl compute droplet get mc-emcomm-stage --format ID --no-header)
doctl databases firewalls replace "$new" --rule "droplet:$droplet"
```

The timestamp has the format that `backups` prints, not RFC 3339. Set the
trusted sources at once: a cluster without any accepts connections from
anywhere.

### Cut over

```sh
./cut-over.sh "$new"            # connects read-only and reports; changes nothing
./cut-over.sh "$new" --apply    # after confirmation
```

Check that the owner is `mc_emcomm`, that `citext` and `postgis` are listed, and
that the last migration is the one expected. Everything written since the
restore point is lost to stage, so say so when you ask.

`--apply` rewrites `DATABASE_URL` and the CA certificate, restarts the app, and
waits for it to be ready. If the restore point is older than the last migration,
then run `deploy.sh` on the droplet to migrate (the `deploy-stage` skill, "If the
deploy failed").

To go back, while the old cluster still exists:

```sh
HOST=$(doctl compute droplet get mc-emcomm-stage --format PublicIPv4 --no-header)
ssh root@"$HOST" 'cd /etc/mc-emcomm && for f in app.env ca-certificate.crt; do
  cat $f.before-cutover > $f; done && systemctl restart app'
```

When the user is satisfied, remove the `*.before-cutover` files, which hold
credentials. Delete the old cluster (`doctl databases delete ID --force`) only
after `./cluster.sh` shows it as not used by stage, and after a confirmation of
its own: its backups go with it. Clusters cannot be renamed with `doctl`, so from
then on pass the new name as `DB_CLUSTER` to `provision.sh`, and update
DEPLOY.md's resource table.

## Upgrade the major version

SPEC.md §17 keeps development, CI, and stage on the newest major DigitalOcean
offers. Move development and CI first (`dev/mix/`, `.github/workflows/ci.yml`),
so the tests have passed on it and `dump.sh` has a client new enough, and
`--version` in `deploy/do/provision.sh`.

```sh
doctl databases options versions --engine pg
```

Take a dump, then confirm the cluster and the target version with the user.
An upgrade cannot be undone, and the database is unavailable during it. `doctl`
has no command for it; this hands the token to `curl` on stdin:

```sh
printf 'header = "Authorization: Bearer %s"\n' "$(doctl auth token)" |
  curl -fsS -K - -X PUT -H 'Content-Type: application/json' \
    -d '{"version": "<target major>"}' \
    https://api.digitalocean.com/v2/databases/CLUSTER/upgrade
doctl databases get CLUSTER --format Name,Version,Status --no-header
```

The host, credentials, CA certificate, and trusted sources stay the same, so
`app.env` does not change. Connections can be refused for about a minute after
the new version is reported as online. Then check `./cluster.sh`,
`SELECT postgis_full_version();` through `./sql.sh`, and
`https://stage.monroecountyemcomm.org/healthz/ready`.

## Start the database over

For a rewritten migration history, and only before the app is live (SPEC.md
§7.24). It **deletes every member, operation, and account on stage**. Offer a
dump first, and have the user confirm the deletion with the cluster and
`mc_emcomm_stage` named.

```sh
./prepare-database.sh CLUSTER --check     # the admin connection works
HOST=$(doctl compute droplet get mc-emcomm-stage --format PublicIPv4 --no-header)
ssh root@"$HOST" systemctl stop app
doctl databases db delete CLUSTER mc_emcomm_stage --force
doctl databases db create CLUSTER mc_emcomm_stage
./prepare-database.sh CLUSTER             # extensions, owner
```

Its last line must show the owner `mc_emcomm` and the extensions `citext` and
`postgis`. Then migrate and start the app with the `deploy-stage` skill: deploy
the commit that has the new history, or if the droplet already has it, run
`deploy.sh` there, since pushing it again does nothing. Finally create the first
administrator with the `stage-accounts` skill. Files in Spaces are not deleted.
