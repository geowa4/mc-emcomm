---
type: reference
title: Agent Skills
description: Map of the coding-agent skills in .claude/skills. It says which procedure each skill owns (deploying, provisioning, database, accounts and secrets on stage; running the app, testing the MCP connector, and adding tools, migrations and pages in development), how skills relate to SPEC.md, CONTRIBUTING.md, DEPLOY.md and this wiki, the safety rules they share, and how to add one.
tags: [skills, agents, workflow, stage, deployment, runbook, development]
verified:
  - by: openwiki/0.10.1
    at: 2026-12-24T18:08:48.884Z
sources:
  - id: openwiki-source-e60df6f9283ac49b60149f51
    resource: repo://.claude/skills/add-liveview/SKILL.md
  - id: openwiki-source-18387f90c610840e63f1f5ec
    resource: repo://.claude/skills/add-mcp-tool/SKILL.md
  - id: openwiki-source-e861243df8e6d1148ae35cb0
    resource: repo://.claude/skills/deploy-stage/SKILL.md
  - id: openwiki-source-97f309431aea8c9e4471ef74
    resource: repo://.claude/skills/stage-accounts/SKILL.md
  - id: openwiki-source-23e13af73a76722bdb0c139f
    resource: repo://.claude/skills/stage-database/scripts/cut-over.sh
  - id: openwiki-source-b17b3ceb56a573b707939449
    resource: repo://.claude/skills/stage-database/scripts/prepare-database.sh
  - id: openwiki-source-b16b89bdd5ec2550f1c85694
    resource: repo://.claude/skills/stage-database/scripts/sql.sh
  - id: openwiki-source-3956cbdebbe68ffaa677bd08
    resource: repo://.claude/skills/stage-database/SKILL.md
  - id: openwiki-source-48eda04c6ae615dddb2e46a3
    resource: repo://.claude/skills/write-migration/SKILL.md
  - id: openwiki-source-8037e2358a2c4f9b2c722a11
    resource: repo://AGENTS.md
  - id: openwiki-source-f317ee207e1653d2033c81a4
    resource: repo://CONTRIBUTING.md
  - id: openwiki-source-1a6effb048d19cdd34576d31
    resource: repo://DEPLOY.md
  - id: openwiki-source-fc90815399c0f83f610478c8
    resource: repo://test/project/docs_test.exs
generated: { by: "claude-code", at: "2026-12-24T18:08:48.884Z" }
---

# Agent Skills

Procedures that only a coding agent carries out are skills: `.claude/skills/<name>/SKILL.md`, with helper scripts beside some of them. An agent loads a skill when a task matches its description, so the steps cost nothing in other sessions. `.agents/skills/<name>` is a relative symlink to the same directory, for agents that look there.

This page says which skill owns what. The steps themselves are only in the skills.

## Which skill to use

### Stage

| Task | Skill | Scripts |
| --- | --- | --- |
| Deploy, verify, retry a failed deploy, roll back, or see which commit runs | `deploy-stage` | uses `deploy/do/git-push.sh` |
| Create the infrastructure, replace the droplet, set up the tunnel and DNS, repair the bucket's CORS rule, reinstall Erlang and Elixir, change the public host | `provision-stage` | `copy-stage-env.sh`, `set-bucket-cors.sh`; uses `deploy/do/provision.sh` |
| Query, dump, restore, cut over, upgrade PostgreSQL, start the database over | `stage-database` | `cluster.sh`, `sql.sh`, `dump.sh`, `prepare-database.sh`, `cut-over.sh` |
| Create the first administrator, promote another, reset two-factor authentication, revoke connector tokens | `stage-accounts` | none; runs `McEmcomm.Release` functions |
| Replace a credential | `rotate-stage-secrets` | `rotate.sh` |

Background: [Deployment and Configuration](../operations/deployment-and-configuration.md).

### Development

| Task | Skill | Background |
| --- | --- | --- |
| Run the app, start a second server, log in as a seeded user, check a page in a browser, query, re-seed or reset the database | `run-dev-app` (`second-server.sh`) | [Local Dev Environment](../operations/dev-environment.md) |
| Call `/mcp` as a seeded member, or read a connector error | `test-mcp-connector` (`mcp.sh`) | [Testing the MCP and OAuth Layer](../testing/mcp-testing.md) |
| Add or change an MCP tool | `add-mcp-tool` | [Adding or Changing an MCP Tool](adding-an-mcp-tool.md) |
| Change the schema | `write-migration` | [Database Schema Changes and Migrations](database-migrations.md) |
| Add or move a page or route | `add-liveview` | [Adding a LiveView or Route](adding-a-liveview-or-route.md) |

`add-mcp-tool`, `write-migration` and `add-liveview` refer to those three wiki pages by path, so moving or renaming one of the pages breaks a skill.

Skills also refer to each other instead of repeating steps. A droplet rebuild (`provision-stage`) ends with a deploy (`deploy-stage`), and starting the database over (`stage-database`) ends with a deploy and a first administrator (`stage-accounts`).

## Where knowledge belongs

| Place | Holds |
| --- | --- |
| `SPEC.md` | Intent, permissions and policy. Nothing overrides a MUST there |
| `CONTRIBUTING.md`, `DEPLOY.md` | Reference: setup, configuration, resources, file locations, units |
| `.claude/skills/` | Procedures: the order of steps, the commands, what to confirm, how to verify |
| A Credo check or a test | Any rule a program can decide (see [Project Checks](../testing/project-checks.md)) |
| `openwiki/` | Generated explanation. Source, tests and the documents win where they disagree |
| `AGENTS.md` | Only what every session needs |

## Safety rules the stage skills share

- **A request covers what it names.** A request to commit or push is not a request to deploy.
- **Look first.** Each skill starts with a check that changes nothing, such as `rotate.sh check`, `cut-over.sh` without `--apply`, or `prepare-database.sh --check`. `sql.sh` is read-only unless it is given `--write`.
- **Confirm before a change that is hard to undo**, with the target named: the commit, the account's email address, the cluster.
- **Never show a secret.** Values go through pipes and SSH stdin, never through an argument or the transcript, and `app.env` is never printed. A value only the user has is typed by them in their own terminal.
- **Verify afterwards.** An exit code is not proof: the deploying `git push` exits 0 even when the deploy failed.
- **Identity for two-factor resets.** The user must say that they confirmed the member's identity through another channel.

In development, `run-dev-app` protects the user's own work in the same way: it does not stop their server, and it resets the database only when asked.

## Adding or changing a skill

1. Create `.claude/skills/<name>/SKILL.md` with front matter `name` (the directory name) and `description`. The description decides when an agent loads the skill, so name the tasks and the words a request would use.
2. Link it: `ln -s ../../.claude/skills/<name> .agents/skills/<name>`.
3. Put a sequence that is easy to get wrong, or that handles a secret, in a script beside it.
4. Move the procedure; do not copy it. Leave a pointer in `CONTRIBUTING.md` or `DEPLOY.md`.
5. Run `mix test test/project/docs_test.exs`. It checks the name, the description and the link, and that every section, function and variable the skill cites exists. Skill scripts are not covered by a test, so run `shellcheck` on them.
