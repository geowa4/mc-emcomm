defmodule McEmcommWeb.TemplateContractTest do
  @moduledoc """
  Names that a template, its LiveView, and its hooks share. The compiler does
  not see a mismatch, and a renamed id fails silently for whoever relies on a
  screen reader.
  """
  use ExUnit.Case, async: true

  @files Path.wildcard("lib/mc_emcomm_web/**/*.{ex,heex}")
  @references ~r/\b(?:aria-labelledby|aria-describedby|aria-controls|for|popovertarget)="([a-z][\w-]*)"|\bhref="#([a-z][\w-]*)"/

  test "every id a template refers to exists in it or in a component" do
    components = ids("lib/mc_emcomm_web/components/map_components.ex")

    dangling =
      for path <- @files,
          reference <- Regex.scan(@references, File.read!(path), capture: :all_but_first),
          id = List.last(reference),
          id not in ids(path) and id not in components,
          do: {path, id}

    assert dangling == []
  end

  test "every form has an id, so tests can find it and LiveView can recover it" do
    for path <- @files,
        # Not the `<.form>` and `<.form ...>` that documentation mentions.
        [tag] <- Regex.scan(~r/<\.?form\s(?:[^>{]|\{[^}]*\}+|=>|->)*>/s, File.read!(path)) do
      assert tag =~ ~r/\bid=|\.\.\./, "#{path}: #{tag}"
    end
  end

  test "every event a LiveView binds has a handler" do
    unhandled =
      for path <- @files,
          source = File.read!(path),
          source =~ "use McEmcommWeb, :live_view",
          [event] <-
            Regex.scan(~r/phx-(?:click|submit|change|blur|keydown)="([\w:]+)"/, source,
              capture: :all_but_first
            ),
          not (source =~ ~r/handle_event\(\s*"#{event}"/),
          uniq: true,
          do: {path, event}

    assert unhandled == []
  end

  defp ids(path) do
    # Written in the template, or a component's default.
    ~r/\bid="([\w-]+)"|attr :id, :string, default: "([\w-]+)"/
    |> Regex.scan(File.read!(path), capture: :all_but_first)
    |> Enum.map(&List.last/1)
  end
end
