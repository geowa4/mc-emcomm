Enum.each(Path.wildcard("credo/*.ex"), fn path ->
  Code.ensure_loaded?(
    Module.concat([McEmcomm.Credo, path |> Path.basename(".ex") |> Macro.camelize()])
  ) ||
    Code.require_file(path)
end)

defmodule McEmcomm.Credo.ProjectChecksTest do
  # Each check of credo/*.ex refuses the mistake it exists for and accepts the
  # alternative its message recommends.
  use Credo.Test.Case, async: true

  alias McEmcomm.Credo

  # `mix prepush` runs `mix credo` and the tests in one VM, and there Credo has
  # started its supervisor itself.
  case Application.ensure_all_started(:credo) do
    {:ok, _} -> :ok
    {:error, {:credo, {{:already_started, _pid}, _start}}} -> :ok
  end

  defp issues(source, check, params \\ [], filename \\ "lib/sample.ex") do
    source |> to_source_file(filename) |> run_check(check, params)
  end

  describe "Boundaries" do
    @rules [
      rules: [
        %{files: ~r"^lib/tools/", forbid: [McEmcomm.Repo, :httpc], why: "reason"},
        %{files: ~r"^test/", except: ~r"slow", forbid: [{Process, :sleep}], why: "reason"}
      ]
    ]

    test "refuses a module however it is named, only where the rule applies" do
      for body <- [
            "alias McEmcomm.Repo",
            "alias McEmcomm.{Accounts, Repo}",
            "def a, do: McEmcomm.Repo.all(X)",
            ~s|def a, do: :httpc.request("u")|
          ] do
        source = "defmodule A do\n  #{body}\nend"
        assert [%{message: message}] = issues(source, Credo.Boundaries, @rules, "lib/tools/a.ex")
        assert message =~ "reason"
        assert issues(source, Credo.Boundaries, @rules, "lib/other/a.ex") == []
      end
    end

    test "refuses one function of a module and honours except" do
      source =
        "defmodule A do\n  def a, do: Process.sleep(5)\n  def b, do: Process.monitor(self())\nend"

      assert [_] = issues(source, Credo.Boundaries, @rules, "test/a_test.exs")
      assert issues(source, Credo.Boundaries, @rules, "test/slow_test.exs") == []
    end
  end

  test "UserEmailLookup refuses users found by the email column" do
    assert [_] = issues("Repo.get_by(User, email: email)", Credo.UserEmailLookup)
    assert [_] = issues("Repo.get_by!(Accounts.User, email: email)", Credo.UserEmailLookup)
    assert [_] = issues("User |> Repo.get_by(email: email)", Credo.UserEmailLookup)
    assert issues("Repo.get_by(User, id: id)", Credo.UserEmailLookup) == []
    assert issues("Repo.get_by(UserEmail, email: email)", Credo.UserEmailLookup) == []
    assert issues("Accounts.get_user_by_email(email)", Credo.UserEmailLookup) == []
  end

  describe "CastProgrammaticField" do
    defp schema(cast) do
      """
      defmodule Note do
        @fields ~w(body member_id)a
        schema "notes" do
          field :public_id, :string
          field :verified, :boolean
          belongs_to :member, Member
        end
        def changeset(note, attrs), do: #{cast}
      end
      """
    end

    @params [fields: [:verified]]

    test "refuses foreign keys and configured columns, listed or in an attribute" do
      for cast <- [
            "cast(note, attrs, [:body, :member_id])",
            "note |> cast(attrs, @fields)",
            "note |> cast(attrs, [:body] ++ @fields)",
            "Ecto.Changeset.cast(note, attrs, [:verified])"
          ] do
        assert [_] = cast |> schema() |> issues(Credo.CastProgrammaticField, @params)
      end
    end

    test "accepts other columns and grandfathered keys" do
      assert "cast(note, attrs, [:body, :public_id])"
             |> schema()
             |> issues(Credo.CastProgrammaticField, @params) == []

      assert "cast(note, attrs, [:member_id])"
             |> schema()
             |> issues(Credo.CastProgrammaticField,
               grandfathered: %{"lib/sample.ex" => [:member_id]}
             ) == []
    end
  end

  describe "SafeMigration" do
    defp migration(body, attributes \\ "") do
      "defmodule M do\n  use Ecto.Migration\n  #{attributes}\n  def change do\n    #{body}\n  end\nend"
    end

    defp migration_issues(source, version \\ 20_270_101_000_000) do
      issues(
        source,
        Credo.SafeMigration,
        [after: 20_260_831_000_000],
        "priv/repo/migrations/#{version}_m.exs"
      )
    end

    @concurrent "@disable_ddl_transaction true\n  @disable_migration_lock true"

    test "refuses what breaks or blocks the release still running" do
      for body <- [
            "rename table(:members), :a, to: :b",
            "alter table(:members) do\n remove :a\n end",
            "alter table(:members) do\n modify :a, :text\n end",
            "drop table(:members)",
            "create index(:members, [:a])",
            "create index(:members, [:a], concurrently: true)",
            ~s|create constraint(:members, :c, check: "a > 0")|,
            ~s|execute "ALTER TABLE members RENAME COLUMN a TO b"|,
            ~s|execute "ALTER TABLE members ADD CONSTRAINT c CHECK (a > 0)"|,
            ~s|execute "CREATE INDEX i ON members (a)"|
          ] do
        assert [_ | _] = body |> migration() |> migration_issues(), body
      end
    end

    test "accepts the safe forms" do
      for source <- [
            migration("alter table(:members) do\n add :a, :text\n end"),
            migration("create index(:members, [:a], concurrently: true)", @concurrent),
            migration(~s|create constraint(:members, :c, check: "a > 0", validate: false)|),
            migration(~s|execute "ALTER TABLE members VALIDATE CONSTRAINT c", ""|),
            migration(
              "create table(:notes) do\n add :a, :text\n end\n create index(:notes, [:a])"
            )
          ] do
        assert migration_issues(source) == [], source
      end
    end

    test "ignores down/0 and migrations that predate it" do
      assert migration_issues(
               "defmodule M do\n def up, do: :ok\n def down do\n drop table(:a)\n end\nend"
             ) == []

      assert "drop table(:members)" |> migration() |> migration_issues(20_260_831_000_000) == []
    end
  end

  test "MarkupAssertion refuses markup and accepts copy" do
    test_file = "test/a_test.exs"

    for source <- [
          ~S|assert html =~ "<svg"|,
          ~S|assert html =~ ~s(id="save")|,
          ~S|refute html =~ "<li>#{x}"|
        ] do
      assert [_] = issues(source, Credo.MarkupAssertion, [], test_file)
    end

    for source <- [
          ~S|assert html =~ "Profile updated"|,
          ~S|assert header =~ ~s(error="invalid_token")|
        ] do
      assert issues(source, Credo.MarkupAssertion, [], test_file) == []
    end
  end

  test "AsyncGlobalState refuses global changes only in async modules" do
    body = "setup do\n Application.put_env(:a, :b, 1)\n end"
    module = &"defmodule A do\n use ExUnit.Case, async: #{&1}\n #{body}\nend"
    assert [_] = issues(module.(true), Credo.AsyncGlobalState)
    assert issues(module.(false), Credo.AsyncGlobalState) == []
  end

  test "InlineScript refuses what the CSP blocks" do
    heex = &~s|defmodule A do\n def render(assigns) do\n ~H"""\n #{&1}\n """\n end\nend|
    assert [_] = issues(heex.("<script>go()</script>"), Credo.InlineScript)
    assert [_] = issues(heex.(~s|<button onclick="go()">Go</button>|), Credo.InlineScript)

    assert issues(
             heex.(~s|<script :type={Phoenix.LiveView.ColocatedHook} name=".Go"></script>|),
             Credo.InlineScript
           ) == []
  end
end
