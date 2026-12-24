---
name: write-migration
description: Change the database schema safely. Use when adding, renaming, tightening, or dropping a column, table, index, or constraint, when a change needs an Ecto migration, or when mix credo reports MC0004.
---

# Write a migration

A deploy migrates the database while the old release is still serving, then
restarts the app. So the release running **now** must work with the schema you
are about to create, and so must any release you might roll back to.

`mix credo` refuses most unsafe migrations. `mix credo explain MC0004` lists the
accepted forms. `openwiki/workflows/database-migrations.md` has the background
and a table of common cases.

## 1. Decide whether it takes more than one deploy

One deploy is enough when the old release can ignore the change: a new table, a
new column that is nullable or has a constant default, a concurrent index.

Renaming, dropping, or tightening takes several, because migrations that ship
together run together:

1. **Expand**: add the new shape, and ship the code that uses it. If it replaces
   something, write both and backfill the existing rows. The old release keeps
   writing only the old shape until the restart.
2. **Stop using the old one**: remove it from the code, the Ecto schema included.
   Ecto selects every field a schema declares, so a field nobody reads still
   breaks when its column goes.
3. **Contract**: drop or tighten, in a later deploy.

Write only the current step's migration, and tell the user what is left for a
later deploy.

The check does not see these, so look for them yourself:

- A new column that is `null: false` without a default: the old release's inserts
  fail.
- A `validate: false` constraint or a unique index: it does not wait for the new
  code, and refuses the old release's writes as soon as it exists.
- A new enum value: `Ecto.Enum` in an older release cannot load it, which matters
  when rolling back.
- A new PostgreSQL extension: the app's database user may not be allowed to
  create it. The `doadmin` user has to enable it on stage first.

## 2. Write it

```sh
mix ecto.gen.migration name_using_underscores
```

- Never edit `20260831000000_create_initial_schema` or any migration that has
  been pushed or deployed. Databases that ran it will not run it again. Write a
  new one.
- In a header comment, say why the old release tolerates it and what a later
  deploy still has to do.
- For DDL that may wait on a lock or run long, set a limit, so that a blocked
  migration fails instead of queueing every other query behind it:

  ```elixir
  execute "SET LOCAL lock_timeout = '5s'", "SET LOCAL lock_timeout = '5s'"
  ```

  Use `statement_timeout` the same way. `SET LOCAL` needs the migration's
  transaction, so it does nothing in a concurrent index migration.
- Give each concurrent index its own migration. A build that fails leaves an
  invalid index behind: drop it before retrying, and do not use
  `create_if_not_exists`, which would accept the invalid one.

## 3. Change what goes with it

- The Ecto schema and changeset. Fields the code sets stay out of `cast/3`.
- `test/mc_emcomm/schema_contract_test.exs`: a foreign key that does not delete
  with its parent, or a point searched by distance, belongs in its lists. A field
  holding a credential needs `redact: true`.
- SPEC.md §7, only if a rule changes. It does not list columns.
- `priv/repo/seeds.exs`, if development data should show the new shape. It must
  stay safe to run twice, and everyone in it is fictional (§19). Seeds never run
  on stage, so existing rows there need a migration.

## 4. Run it

`mix test` applies new migrations to the test database first. Finish with
`mix precommit`.

If you rewrite a migration that was never pushed or deployed, a database that
already ran it keeps the old version, because Ecto compares only the timestamp.
Before editing, if it is the latest migration, undo it with `mix ecto.rollback`
in development and `MIX_ENV=test mix ecto.rollback` in test. If it is already
edited, recreate the **test** database:

```sh
MIX_ENV=test mix ecto.drop
mix test          # creates and migrates it again
```

Do not leave out `MIX_ENV=test`: without it the command drops the development
database. If the drop reports that the database is in use, another test run is
probably using it; wait for that run. To reset the development database, use the
`run-dev-app` skill.

## Before the contracting deploy

The release on stage, not just `trunk`, must have stopped using what you remove:

```sh
curl -s https://stage.monroecountyemcomm.org/healthz/version   # {"version":"<deployed sha>"}
git merge-base --is-ancestor <commit that stopped using it> <deployed sha> && echo deployed
git grep -n <column or table> <deployed sha> -- lib
```

Then put `# credo:disable-for-next-line McEmcomm.Credo.SafeMigration` above the
operation, with that deployed commit in a comment. The deploy itself is the
`deploy-stage` skill. Tell the user that afterwards stage cannot be rolled back
to a release that still uses what was removed.
