defmodule McEmcomm.Credo.CastProgrammaticField do
  use Credo.Check,
    id: "MC0003",
    base_priority: :higher,
    category: :warning,
    param_defaults: [fields: [], grandfathered: %{}],
    explanations: [
      check: """
      Foreign keys, ownership, and privilege or credential columns are set by
      the code that knows them, never taken from params. Put them on the struct
      before the changeset instead of listing them in `cast/3`:

          %OperationRsvp{operation_id: operation.id, member_id: member.id}
          |> OperationRsvp.changeset(attrs)
      """,
      params: [
        fields: "Field names that are never cast, besides every `belongs_to` key.",
        grandfathered: """
        Path to the keys a schema already cast when this check was added. Each
        relies on a context overwriting the caller's value; do not add to it.
        """
      ]
    ]

  @impl Credo.Check
  def run(%SourceFile{filename: filename} = source_file, params) do
    ctx = Context.build(source_file, params, __MODULE__)
    ctx = put_param(ctx, :allowed, Map.get(ctx.params.grandfathered, filename, []))
    ctx = put_param(ctx, :attributes, atom_list_attributes(source_file))
    ctx = put_param(ctx, :fields, ctx.params.fields ++ foreign_keys(source_file))
    Credo.Code.prewalk(source_file, &walk/2, ctx).issues
  end

  defp foreign_keys(source_file) do
    Credo.Code.prewalk(
      source_file,
      fn
        {:belongs_to, _, [name | _]} = ast, acc when is_atom(name) -> {ast, [:"#{name}_id" | acc]}
        {:field, _, [name, :id | _]} = ast, acc -> {ast, [name | acc]}
        ast, acc -> {ast, acc}
      end,
      []
    )
  end

  # `@fields ~w(a b)a` and `@fields [:a, :b]`, so `cast(attrs, @fields)` is seen through.
  defp atom_list_attributes(source_file) do
    Credo.Code.prewalk(
      source_file,
      fn
        {:@, _, [{name, _, [value]}]} = ast, acc -> {ast, Map.put(acc, name, atoms(value, %{}))}
        ast, acc -> {ast, acc}
      end,
      %{}
    )
  end

  defp walk({:cast, meta, args} = ast, ctx) when is_list(args) and length(args) in 2..4,
    do: {ast, check(ctx, args, meta)}

  defp walk({{:., meta, [{:__aliases__, _, [:Ecto, :Changeset]}, :cast]}, _, args} = ast, ctx),
    do: {ast, check(ctx, args, meta)}

  defp walk({{:., meta, [{:__aliases__, _, [:Changeset]}, :cast]}, _, args} = ast, ctx),
    do: {ast, check(ctx, args, meta)}

  defp walk(ast, ctx), do: {ast, ctx}

  # The permitted list is the last argument, or the one before `opts`.
  defp check(ctx, args, meta) do
    args
    |> Enum.flat_map(&atoms(&1, ctx.params.attributes))
    |> Enum.filter(&(&1 in ctx.params.fields and &1 not in ctx.params.allowed))
    |> Enum.uniq()
    |> Enum.reduce(ctx, fn field, ctx ->
      put_issue(
        ctx,
        format_issue(ctx,
          message:
            "#{field} is set by the code, not by params: put it on the struct before the " <>
              "changeset instead of casting it.",
          trigger: "cast",
          line_no: meta[:line]
        )
      )
    end)
  end

  defp atoms(list, attributes) when is_list(list) do
    if Keyword.keyword?(list) and list != [],
      do: [],
      else: Enum.flat_map(list, &if(is_atom(&1), do: [&1], else: atoms(&1, attributes)))
  end

  defp atoms({:sigil_w, _, [{:<<>>, _, [words]}, ~c"a"]}, _attributes) when is_binary(words),
    do: words |> String.split() |> Enum.map(&String.to_atom/1)

  defp atoms({:@, _, [{name, _, _}]}, attributes), do: Map.get(attributes, name, [])

  defp atoms({:++, _, [left, right]}, attributes),
    do: atoms(left, attributes) ++ atoms(right, attributes)

  defp atoms(_ast, _attributes), do: []
end
