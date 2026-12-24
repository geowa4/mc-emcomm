---
name: run-dev-app
description: Launch and drive this app locally. Use when asked to run, start, open, or screenshot the app, to check a change in a real browser, to log in as a seeded user, or to query, re-seed, or reset the development database.
---

# Run the app in development

The app needs PostGIS and an S3-compatible store. `mix dev.server` starts both in
podman, migrates, serves http://localhost:4000, and seeds. On a fresh clone run
`mix podman.up` and `mix setup` first. CONTRIBUTING.md § Setup describes the
pieces.

## 1. See what is already running

```sh
curl -s -m 5 -w '\n%{http_code}\n' http://localhost:4000/healthz/ready
lsof -nP -iTCP:4000 -sTCP:LISTEN
```

- **Nothing on 4000**: run `mix dev.server` in the background and wait for
  `/healthz/ready` to answer `ready`.
- **This app answers**: it is probably the user's own server. Do not stop or
  restart it. It reloads code from the same working tree, so use it as it is, or
  start a second one.
- **It shows a compile error saying to restart the server**: `mix.exs`,
  `mix.lock`, or a file in `config/` changed after it started, and a running
  server loads neither new dependencies nor new configuration. Tell the user it
  needs a restart, and use a second server meanwhile.

## 2. Start a second server

```sh
.claude/skills/run-dev-app/scripts/second-server.sh [PORT]   # default 4001
```

Run it in the background and wait for `/healthz/ready` on its port. Setting only
`PORT` is not enough: the metrics listener is fixed at 9091 in development and
collides with the first server. The script gives it a free port, leaves out the
asset watchers and the APRS client, and points QR codes and the MCP connector at
its own port.

Both servers use one database, so what you change shows up in the user's app.
Live updates do not cross from one server to the other.

## 3. Log in

Every account in `priv/repo/seeds.exs` has the password in `seed_password` there.

| Account | Role |
|---|---|
| `admin@monroecountyemcomm.org` | administrator |
| `member1@monroecountyemcomm.org` | approved member, no position |
| `pending@monroecountyemcomm.org` | awaiting approval |

The seeds leave two-factor authentication off, but the user may have turned it on.
Then both password and email-link logins stop at `/users/two-factor`, and
re-seeding does not clear it. Use `member1@` if a member will do. Otherwise ask
the user for a code, or whether you may turn it off. Emails, login links included,
are at `/dev/mailbox` on the server that sent them.

## 4. Drive a real browser

LiveView tests do not run the JavaScript hooks: uploads, maps, and geolocation
need a browser. Without a browser tool that works unattended, use
`puppeteer-core` with the installed Chrome. Install it in a temporary directory,
never in the repository (`npm init -y && npm i puppeteer-core`):

```js
// check.mjs: SEED_PASSWORD=... node check.mjs
import puppeteer from "puppeteer-core";

const base = process.env.BASE ?? "http://localhost:4001";
const browser = await puppeteer.launch({ channel: "chrome", headless: true });
try {
  const page = await browser.newPage();
  page.on("pageerror", (error) => console.log("page error:", error.message));

  const form = "#login_form_password";
  await page.goto(`${base}/users/log-in`);
  await page.waitForSelector("[data-phx-main].phx-connected");
  await page.type(`${form} input[type=email]`, "member1@monroecountyemcomm.org");
  await page.type(`${form} input[type=password]`, process.env.SEED_PASSWORD);
  // The form's first button only shows the password.
  await page.click(`${form} button[name="user[remember_me]"]`);
  await page.waitForFunction(() => location.pathname !== "/users/log-in");
  console.log("logged in at", page.url()); // /users/two-factor: see above

  await page.goto(`${base}/app`);
  await page.waitForSelector("[data-phx-main].phx-connected");
  await page.screenshot({ path: "app.png", fullPage: true });
} finally {
  await browser.close();
}
```

Wait for `.phx-connected` after every page load; events sent earlier are lost.
Look at the screenshot, not only the exit code. Puppeteer uses a throwaway
profile. In the user's own browser, logging in on 4001 also replaces their
session on 4000, because cookies ignore the port.

## 5. Query the database

```sh
podman exec mc-emcomm-pg psql -U postgres -d mc_emcomm_dev -c 'select ...'
```

The Tidewave MCP tools (`execute_sql_query`, `project_eval`) do the same inside
the server on 4000, when it is running.

## 6. Re-seed

The seeds are idempotent, and `mix dev.server` runs them at every start. While a
server is running, `mix run priv/repo/seeds.exs` fails, because it starts the
whole app and the metrics port is taken. Run them inside the server with Tidewave
`project_eval`:

```elixir
Code.eval_file("priv/repo/seeds.exs")
```

## 7. Reset the database

**This deletes the user's local data. Do it only when the user asked for a
reset.** The same goes for `mix ecto.reset`, `mix ecto.drop`, and
`mix podman.down`, which also deletes the database volume. If a permission rule
blocks one, stop and tell the user. Do not reach the same result another way.

With no server running, use `mix ecto.reset`. A running server holds connections
that make it fail, so force the drop:

```sh
mix ecto.drop --force-drop && mix ecto.create && mix ecto.migrate
```

The running server still holds type ids from the old database, and queries on
`citext` or `geography` columns fail with `cache lookup failed for type`. Restart
its Repo with `project_eval`, then seed as above:

```elixir
Supervisor.terminate_child(McEmcomm.Supervisor, McEmcomm.Repo)
Supervisor.restart_child(McEmcomm.Supervisor, McEmcomm.Repo)
```

The test database is separate and is not affected.

## 8. Clean up

- Stop the server you started, by its task or process id, and check that its
  port is free. Leave the user's server and the containers running.
- Remove the rows and uploads you created. S3Mock loses every object when its
  container stops, so a missing image may only mean it was restarted.
- Tell the user about anything you left behind.
