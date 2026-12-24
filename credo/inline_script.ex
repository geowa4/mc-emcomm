defmodule McEmcomm.Credo.InlineScript do
  use Credo.Check,
    id: "MC0007",
    base_priority: :higher,
    category: :warning,
    explanations: [
      check: """
      The Content-Security-Policy allows scripts by nonce only and LiveView does
      not run scripts it patches in, so a bare `<script>` in a template does
      nothing. Write a colocated hook:

          <script :type={Phoenix.LiveView.ColocatedHook} name=".CopyId">
            export default { mounted() { ... } }
          </script>

      Inline `on*=` handlers are blocked by the same policy.
      """
    ]

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    ctx = Context.build(source_file, params, __MODULE__)
    Credo.Code.prewalk(source_file, &walk/2, ctx).issues
  end

  defp walk({:sigil_H, meta, [{:<<>>, _, [template]}, _]} = ast, ctx) when is_binary(template) do
    bare_script? =
      ~r/<script\b[^>]*>/
      |> Regex.scan(template)
      |> Enum.any?(fn [tag] -> not String.contains?(tag, "ColocatedHook") end)

    if bare_script? or template =~ ~r/\son(click|change|submit|load|input|keydown)=/ do
      {ast,
       put_issue(
         ctx,
         format_issue(ctx,
           message:
             "Inline scripts and on*= handlers are blocked by the CSP; use a colocated hook.",
           trigger: "~H",
           line_no: meta[:line]
         )
       )}
    else
      {ast, ctx}
    end
  end

  defp walk(ast, ctx), do: {ast, ctx}
end
