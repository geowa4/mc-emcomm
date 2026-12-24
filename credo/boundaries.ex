defmodule McEmcomm.Credo.Boundaries do
  use Credo.Check,
    id: "MC0001",
    base_priority: :higher,
    category: :design,
    param_defaults: [rules: []],
    explanations: [
      check: """
      Keeps modules and functions out of the parts of the tree where this
      project has decided they do not belong. The rules, each with its reason,
      are configured in `.credo.exs`.
      """,
      params: [
        rules: """
        A list of `%{files: regex, forbid: [module | {module, function}], why: string}`,
        with an optional `except: regex` of paths to leave alone.
        """
      ]
    ]

  @impl Credo.Check
  def run(%SourceFile{filename: filename} = source_file, params) do
    ctx = Context.build(source_file, params, __MODULE__)

    ctx.params.rules
    |> Enum.filter(&applies?(&1, filename))
    |> Enum.flat_map(fn rule ->
      Credo.Code.prewalk(source_file, &walk(&1, &2, rule), ctx).issues
    end)
  end

  defp applies?(rule, filename) do
    filename =~ rule.files and not (is_map_key(rule, :except) and filename =~ rule.except)
  end

  # `alias Foo.{Bar, Baz}` names Foo.Bar without ever spelling it out.
  defp walk({{:., _, [{:__aliases__, meta, base}, :{}]}, _, children} = ast, ctx, rule) do
    names = for {:__aliases__, _, child} <- children, do: Module.concat(base ++ child)
    {ast, Enum.reduce(names, ctx, &check_module(&2, &1, meta, rule))}
  end

  defp walk({{:., meta, [callee, function]}, _, args} = ast, ctx, rule)
       when is_atom(function) and is_list(args) do
    module = module_name(callee)
    ctx = if is_atom(callee), do: check_module(ctx, module, meta, rule), else: ctx

    if {module, function} in rule.forbid do
      {ast, report(ctx, "#{inspect(module)}.#{function}", meta, rule)}
    else
      {ast, ctx}
    end
  end

  defp walk({:__aliases__, meta, parts} = ast, ctx, rule) do
    if Enum.all?(parts, &is_atom/1),
      do: {ast, check_module(ctx, Module.concat(parts), meta, rule)},
      else: {ast, ctx}
  end

  defp walk(ast, ctx, _rule), do: {ast, ctx}

  defp module_name({:__aliases__, _, parts}) do
    if Enum.all?(parts, &is_atom/1), do: Module.concat(parts)
  end

  defp module_name(module) when is_atom(module), do: module
  defp module_name(_callee), do: nil

  defp check_module(ctx, module, meta, rule) do
    if module in rule.forbid, do: report(ctx, inspect(module), meta, rule), else: ctx
  end

  defp report(ctx, trigger, meta, rule) do
    put_issue(
      ctx,
      format_issue(ctx,
        message: "#{trigger} is not used here: #{rule.why}",
        trigger: trigger,
        line_no: meta[:line]
      )
    )
  end
end
