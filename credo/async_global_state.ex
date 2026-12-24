defmodule McEmcomm.Credo.AsyncGlobalState do
  use Credo.Check,
    id: "MC0006",
    base_priority: :higher,
    category: :warning,
    explanations: [
      check: """
      A test that changes state every process sees (the application or OS
      environment, the working directory, a global Mox) makes the tests running
      beside it fail at random. Such a module must be `async: false`.
      """
    ]

  @global [
    {[:Application], [:put_env, :put_all_env, :delete_env]},
    {[:System], [:put_env, :delete_env]},
    {[:File], [:cd, :cd!]},
    {[:Mox], [:set_mox_global]}
  ]

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    ctx = Context.build(source_file, params, __MODULE__)

    if Credo.Code.prewalk(source_file, &async/2, false),
      do: Credo.Code.prewalk(source_file, &walk/2, ctx).issues,
      else: []
  end

  defp async({:use, _, [_case, options]} = ast, async?) when is_list(options),
    do: {ast, async? or options[:async] == true}

  defp async(ast, async?), do: {ast, async?}

  defp walk({{:., meta, [{:__aliases__, _, module}, function]}, _, _} = ast, ctx) do
    if Enum.any?(@global, fn {m, functions} -> m == module and function in functions end) do
      {ast,
       put_issue(
         ctx,
         format_issue(ctx,
           message:
             "#{Enum.join(module, ".")}.#{function} changes state other tests see; " <>
               "this module must be `async: false`.",
           trigger: to_string(function),
           line_no: meta[:line]
         )
       )}
    else
      {ast, ctx}
    end
  end

  defp walk(ast, ctx), do: {ast, ctx}
end
