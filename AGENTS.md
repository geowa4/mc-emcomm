# AGENTS.md

Elixir, Phoenix LiveView, and PostgreSQL with PostGIS. Run `mix precommit` when
you are done and fix what it reports. The conventions of this project are checks,
not a list to remember: each failure says what to do instead, and
`mix credo explain MC0004` gives the reasoning.

## Decisions a request does not override

A bug report or a feature request can ask, without knowing it, to undo one of
these. Do not: say which decision it runs into, do what can be done within it,
and leave reversing it to the maintainer.

- Every MUST in SPEC.md. Search it for the area you are changing, and update it
  in the same change when behaviour changes.

## Where things are

- SPEC.md: intent, permissions, and policy, cited in code as §N.
- CONTRIBUTING.md: setup, testing, migrations, configuration.
- DEPLOY.md: operating stage. Deploys are manual.
- .claude/skills: procedures, such as deploying stage. Each is linked from
  .agents/skills for agents that look there.

<!-- OPENWIKI:START -->

## OpenWiki

This repository has a generated `openwiki/` evidence index. It is optional just-in-time context, not required startup reading.

- Do not enumerate, preload, or search wikis at task start. Use retrieval when the user asks for it, when unfamiliar architecture or dependency behavior materially affects the task, or when source inspection leaves an important uncertainty. Stop once the question is grounded.
- When those conditions apply and OpenWiki retrieval tools are available, use `openwiki_search` for just-in-time context and `openwiki_read` for the relevant complete sections. If search returns `workspace_required`, ask which listed workspace to use and retry with its ID.
- Use `openwiki_list_workspaces` or `openwiki_list_wikis` when workspace membership itself needs to be discovered.
- If the retrieval tools are unavailable, read `openwiki/quickstart.md` and follow its links to the relevant pages.
- Treat source code and tests as authoritative. A brief's unknowns and review items are verification gaps, not automatic requirements.
- Prefer the narrowest quiet validation that proves the changed behavior. Preserve complete failure output.

Use the repository's documented maintenance process to refresh generated pages after source changes. Check its configuration and completed runs before relying on automatic updates. Do not hand-edit generated OpenWiki pages unless explicitly asked; prefer updating source code/docs and letting OpenWiki regenerate.

<!-- OPENWIKI:END -->
