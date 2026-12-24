defmodule McEmcomm.Credo.MarkupAssertion do
  use Credo.Check,
    id: "MC0005",
    base_priority: :high,
    category: :warning,
    explanations: [
      check: """
      Matching a string of markup breaks whenever attributes are reordered.
      Give the element an id and select it:

          # not
          assert html =~ ~s(<button id="save" disabled)

          # but
          assert has_element?(view, "#save[disabled]")

      Matching the visible copy (`html =~ "Profile updated"`) is fine.
      """
    ]

  @markup ~r/<\/?[a-z][a-z0-9-]*[\s>\/]?|\b(id|class|href|aria-[a-z]+|data-[a-z-]+)="/

  @impl Credo.Check
  def run(%SourceFile{filename: filename} = source_file, params) do
    ctx = Context.build(source_file, params, __MODULE__)

    if String.ends_with?(filename, "_test.exs"),
      do: Credo.Code.prewalk(source_file, &walk/2, ctx).issues,
      else: []
  end

  defp walk({:=~, meta, [_left, right]} = ast, ctx) do
    if text(right) =~ @markup do
      {ast,
       put_issue(
         ctx,
         format_issue(ctx,
           message: "Select the element with has_element?/2 instead of matching markup.",
           trigger: "=~",
           line_no: meta[:line]
         )
       )}
    else
      {ast, ctx}
    end
  end

  defp walk(ast, ctx), do: {ast, ctx}

  defp text(string) when is_binary(string), do: string

  defp text({sigil, _, [{:<<>>, _, parts}, _]}) when sigil in [:sigil_s, :sigil_S],
    do: text({:<<>>, [], parts})

  defp text({:<<>>, _, parts}), do: parts |> Enum.filter(&is_binary/1) |> Enum.join(" ")
  defp text(_ast), do: ""
end
