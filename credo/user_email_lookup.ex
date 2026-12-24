defmodule McEmcomm.Credo.UserEmailLookup do
  use Credo.Check,
    id: "MC0002",
    base_priority: :higher,
    category: :warning,
    explanations: [
      check: """
      A user may hold several addresses: `users.email` plus rows in
      `users_emails`. Looking a user up by the column misses the others and
      finds accounts a merge has deactivated.

          # not
          Repo.get_by(User, email: email)

          # but
          Accounts.get_user_by_email(email)
      """
    ]

  @lookups [:get_by, :get_by!]

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params) do
    ctx = Context.build(source_file, params, __MODULE__)
    Credo.Code.prewalk(source_file, &walk/2, ctx).issues
  end

  # Repo.get_by(User, email: ...)
  defp walk(
         {{:., meta, [_repo, function]}, _, [{:__aliases__, _, parts}, clauses | _]} = ast,
         ctx
       )
       when function in @lookups do
    {ast, check(ctx, parts, clauses, meta)}
  end

  # User |> Repo.get_by(email: ...)
  defp walk(
         {:|>, _, [{:__aliases__, _, parts}, {{:., meta, [_repo, function]}, _, [clauses | _]}]} =
           ast,
         ctx
       )
       when function in @lookups do
    {ast, check(ctx, parts, clauses, meta)}
  end

  defp walk(ast, ctx), do: {ast, ctx}

  defp check(ctx, parts, clauses, meta) do
    if List.last(parts) == :User and Keyword.keyword?(clauses) and
         Keyword.has_key?(clauses, :email) do
      put_issue(
        ctx,
        format_issue(ctx,
          message:
            "Look users up with Accounts.get_user_by_email/1: a user may hold several addresses, " <>
              "and deactivated accounts must not be found.",
          trigger: "get_by",
          line_no: meta[:line]
        )
      )
    else
      ctx
    end
  end
end
