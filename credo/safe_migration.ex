defmodule McEmcomm.Credo.SafeMigration do
  use Credo.Check,
    id: "MC0004",
    base_priority: :higher,
    category: :warning,
    param_defaults: [after: 0],
    explanations: [
      check: """
      A deploy migrates the database and only then restarts the app, so the old
      release runs against the new schema. Migrations are therefore
      expand-contract, and must not lock a table that is in use:

        * no `rename`: add the new column, ship code that uses it, drop the old
          one in a later deploy
        * `remove`, `drop table`, and `modify` only once a *deployed* release no
          longer uses the column; say so with
          `# credo:disable-for-next-line McEmcomm.Credo.SafeMigration` and the
          deployed commit
        * an index on an existing table is `concurrently: true`, with
          `@disable_ddl_transaction true` and `@disable_migration_lock true`
        * a check constraint on an existing table is `validate: false`, and
          `VALIDATE CONSTRAINT` runs in a later migration

      Tables created in the same migration are empty and exempt.
      """,
      params: [after: "Version of the last migration that predates the check."]
    ]

  @contracting [:rename, :remove, :remove_if_exists, :modify]
  @drops [:drop, :drop_if_exists]
  @indexes [:index, :unique_index]

  @impl Credo.Check
  def run(%SourceFile{filename: filename} = source_file, params) do
    ctx = Context.build(source_file, params, __MODULE__)

    if checked?(filename, ctx.params.after) do
      # `down` undoes the migration; only what a deploy runs matters.
      ast = source_file |> SourceFile.ast() |> Macro.prewalk(&skip_down/1)
      ctx = put_param(ctx, :created, created_tables(ast))
      ctx = put_param(ctx, :attributes, true_attributes(ast))
      {_ast, ctx} = Macro.prewalk(ast, ctx, &walk/2)
      ctx.issues
    else
      []
    end
  end

  defp checked?(filename, last_exempt) do
    with true <- filename =~ ~r"/migrations/",
         {version, "_" <> _} <- filename |> Path.basename() |> Integer.parse() do
      version > last_exempt
    else
      _other -> false
    end
  end

  defp skip_down({:def, meta, [{:down, _, _} | _]}), do: {:__block__, meta, []}
  defp skip_down(ast), do: ast

  defp created_tables(ast) do
    collect(ast, fn
      {create, _, [{:table, _, [name | _]} | _]}
      when create in [:create, :create_if_not_exists] ->
        to_string(name)

      _ast ->
        nil
    end)
  end

  defp true_attributes(ast) do
    collect(ast, fn
      {:@, _, [{name, _, [true]}]} -> name
      _ast -> nil
    end)
  end

  defp collect(ast, fun) do
    {_ast, found} = Macro.prewalk(ast, [], &{&1, [fun.(&1) | &2]})
    Enum.reject(found, &is_nil/1)
  end

  defp walk({op, meta, [_ | _]} = ast, ctx) when op in @contracting do
    {ast,
     issue(
       ctx,
       meta,
       op,
       "the release still running during a deploy uses the old schema. Expand first, " <>
         "and contract in a later deploy (mix credo explain MC0004)"
     )}
  end

  defp walk({op, meta, [{:table, _, _} | _]} = ast, ctx) when op in @drops do
    {ast, issue(ctx, meta, op, "drop a table only after a deployed release has stopped using it")}
  end

  defp walk({kind, meta, [table | rest]} = ast, ctx) when kind in @indexes do
    cond do
      to_string_safe(table) in ctx.params.created ->
        {ast, ctx}

      not option?(rest, :concurrently, true) ->
        {ast,
         issue(ctx, meta, kind, "an index on an existing table must be `concurrently: true`")}

      not Enum.all?(
        [:disable_ddl_transaction, :disable_migration_lock],
        &(&1 in ctx.params.attributes)
      ) ->
        {ast,
         issue(
           ctx,
           meta,
           kind,
           "a concurrent index needs `@disable_ddl_transaction true` and " <>
             "`@disable_migration_lock true`"
         )}

      true ->
        {ast, ctx}
    end
  end

  defp walk({:constraint, meta, [table, _name | rest]} = ast, ctx) do
    if to_string_safe(table) in ctx.params.created or not has_option?(rest, :check) or
         option?(rest, :validate, false) do
      {ast, ctx}
    else
      {ast,
       issue(
         ctx,
         meta,
         :constraint,
         "add a check constraint with `validate: false`, then VALIDATE CONSTRAINT in a " <>
           "later migration"
       )}
    end
  end

  # The same mistakes, spelled in SQL.
  defp walk({:execute, meta, [sql | _]} = ast, ctx) when is_binary(sql) do
    cond do
      sql =~ ~r/\bRENAME\b|\bDROP\s+(TABLE|COLUMN)\b/i ->
        {ast, issue(ctx, meta, :execute, "expand first, and contract in a later deploy")}

      sql =~ ~r/CREATE\s+(UNIQUE\s+)?INDEX\s+(?!CONCURRENTLY)/i ->
        {ast, issue(ctx, meta, :execute, "create indexes CONCURRENTLY")}

      sql =~ ~r/ADD\s+CONSTRAINT\b.*\bCHECK\b/is and not (sql =~ ~r/NOT\s+VALID/i) ->
        {ast, issue(ctx, meta, :execute, "add CHECK constraints NOT VALID")}

      true ->
        {ast, ctx}
    end
  end

  defp walk(ast, ctx), do: {ast, ctx}

  defp to_string_safe(table) when is_atom(table) or is_binary(table), do: to_string(table)
  defp to_string_safe(_table), do: nil

  defp option?(args, key, value), do: args |> options() |> Keyword.get(key) == value
  defp has_option?(args, key), do: args |> options() |> Keyword.has_key?(key)

  defp options(args) do
    last = List.last(args)
    if Keyword.keyword?(last), do: last, else: []
  end

  defp issue(ctx, meta, trigger, why) do
    put_issue(
      ctx,
      format_issue(ctx,
        message: "#{trigger}: #{why}.",
        trigger: to_string(trigger),
        line_no: meta[:line]
      )
    )
  end
end
