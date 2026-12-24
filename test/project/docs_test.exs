defmodule McEmcomm.Project.DocsTest do
  # Keeps the documents true: what they point at exists, and the settings they
  # list are the ones the code reads.
  use ExUnit.Case, async: true

  @skills Path.wildcard(".claude/skills/*/SKILL.md", match_dot: true)
  @docs ~w(AGENTS.md CONTRIBUTING.md DEPLOY.md README.md SPEC.md) ++ @skills
  @sources ~w(lib test config credo dev priv/repo assets/js .github deploy)
           |> Enum.flat_map(&Path.wildcard("#{&1}/**/*.{ex,exs,heex,js,yml,sh}", match_dot: true))
           |> Kernel.++(~w(mix.exs .sobelow-conf))

  test "every § cited names a section of SPEC.md" do
    sections =
      ~r/^\#{2,3} (\d+(?:\.\d+)?)\.? /m
      |> Regex.scan(File.read!("SPEC.md"), capture: :all_but_first)
      |> List.flatten()
      |> MapSet.new()

    dangling =
      for path <- @sources ++ @docs,
          # Sections of an RFC or of OAuth 2.1 are cited the same way.
          text = Regex.replace(~r/(RFC \d+|OAuth 2\.1) §[\d.]+/, File.read!(path), ""),
          [section] <- Regex.scan(~r/§\s?(\d+(?:\.\d+)?)/, text, capture: :all_but_first),
          section not in sections,
          uniq: true,
          do: {path, "§" <> section}

    assert dangling == []
  end

  test "every CONTRIBUTING.md or DEPLOY.md section cited exists" do
    dangling =
      for path <- @sources ++ @docs,
          [doc, section] <-
            Regex.scan(
              ~r/(CONTRIBUTING|DEPLOY)\.md § ([A-Z][\w&-]*(?: (?:[\w&-]+))*)/,
              File.read!(path),
              capture: :all_but_first
            ),
          headings = headings(doc <> ".md"),
          not Enum.any?(
            headings,
            &(String.starts_with?(section, &1) or String.starts_with?(&1, section))
          ),
          uniq: true,
          do: {path, doc, section}

    assert dangling == []
  end

  test "every skill is named after its directory and linked from .agents/skills" do
    for path <- @skills do
      dir = Path.dirname(path)
      name = Path.basename(dir)

      assert File.read!(path) =~ ~r/\A---\nname: #{name}\ndescription: \S/, path

      assert File.read_link(".agents/skills/#{name}") == {:ok, "../../#{dir}"},
             "run: ln -s ../../#{dir} .agents/skills/#{name}"
    end

    assert length(File.ls!(".agents/skills")) == length(@skills)
  end

  test "every function of this application the documents name exists" do
    {:ok, modules} = :application.get_key(:mc_emcomm, :modules)

    exports =
      for module <- modules, Code.ensure_loaded?(module), into: %{} do
        {inspect(module), module.module_info(:exports)}
      end

    missing =
      for doc <- @docs,
          [name, function, arity] <-
            Regex.scan(~r/`((?:[A-Z]\w*\.)*[A-Z]\w*)\.([a-z_]\w*[?!]?)\/(\d)`/, File.read!(doc),
              capture: :all_but_first
            ),
          # `Net.check_in/2` is short for `McEmcomm.Net.check_in/2`.
          candidates =
            for({m, e} <- exports, m == name or String.ends_with?(m, "." <> name), do: e),
          candidates != [] or String.starts_with?(name, "McEmcomm"),
          not Enum.any?(
            candidates,
            &({String.to_atom(function), String.to_integer(arity)} in &1)
          ),
          uniq: true,
          do: {doc, "#{name}.#{function}/#{arity}"}

    assert missing == []
  end

  test "every element id SPEC.md names is in a template, a component, or a hook" do
    source =
      "lib/mc_emcomm_web/**/*.{ex,heex}"
      |> Path.wildcard()
      |> Enum.map_join("\n", &File.read!/1)

    # The fixed part of `#net-map`, `#edit-checkin-<id>`, and `#rsvp-count-{yes,no}`.
    missing =
      for [id] <-
            Regex.scan(~r/`#([a-z][\w-]*)[^`]*`/, File.read!("SPEC.md"), capture: :all_but_first),
          # Components derive these from the id they are given.
          stem = String.replace(id, ~r/-(coordinates|toggle|title|error|\d+)$/, ""),
          not (source =~ stem) and not form_input?(stem, source),
          uniq: true,
          do: "#" <> id

    assert missing == []
  end

  test "CONTRIBUTING.md documents exactly the MC_EMCOMM_ variables the config reads" do
    assert variables("CONTRIBUTING.md", ~r/`(MC_EMCOMM_[A-Z_]+[A-Z])`/) ==
             variables("config/runtime.exs", ~r/"(MC_EMCOMM_[A-Z_]+)"/)
  end

  test "CONTRIBUTING.md mentions every other variable production reads" do
    documented = File.read!("CONTRIBUTING.md")

    for name <- variables("config/runtime.exs", ~r/(?:get|fetch)_env!?\("([A-Z_0-9]+)"/) do
      assert documented =~ name, "#{name} is read in config/runtime.exs but not documented"
    end
  end

  # `to_form(params, as: "user")` gives the `code` field the id `user_code`.
  defp form_input?(id, source) do
    case String.split(id, "_", parts: 2) do
      [form, field] -> source =~ ~r/as: "#{form}"/ and source =~ "[:#{field}]"
      _no_form -> false
    end
  end

  defp headings(doc) do
    ~r/^\#{2,3} (.+)$/m
    |> Regex.scan(File.read!(doc), capture: :all_but_first)
    |> List.flatten()
  end

  defp variables(path, regex) do
    # Without the comment lines, some of which show how to read one.
    text = Regex.replace(~r/^\s*# .*$/m, File.read!(path), "")

    regex
    |> Regex.scan(text, capture: :all_but_first)
    |> List.flatten()
    |> Enum.uniq()
    |> Enum.sort()
  end
end
