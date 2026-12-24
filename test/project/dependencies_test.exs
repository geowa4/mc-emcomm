defmodule McEmcomm.Project.DependenciesTest do
  # Which packages may enter the lock file.
  use ExUnit.Case, async: true

  @req "Req is the HTTP client"
  @connector "the MCP server and its OAuth server are hand-rolled on Plug (SPEC.md §28)"
  @jobs "periodic work is a supervised GenServer on a timer, like McEmcomm.RetentionScrubber"

  @refused %{
    httpoison: @req,
    tesla: @req,
    hackney: @req,
    anubis_mcp: @connector,
    hermes_mcp: @connector,
    phantom_mcp: @connector,
    ash_ai: @connector,
    ex_mcp: @connector,
    emcp: @connector,
    boruta: @connector,
    ex_oauth2_provider: @connector,
    ex_json_schema: "McEmcomm.MCP.Schema validates; if it is outgrown, the choice is jsv",
    svix: "webhook signatures are verified in McEmcommWeb.Plugs.VerifyResendSignature",
    oban: @jobs,
    quantum: @jobs,
    ua_parser: "user agents are stored raw and never parsed",
    ua_inspector: "user agents are stored raw and never parsed"
  }

  # ISC is the BSD-2-Clause text with fewer words.
  @permissive ~w(MIT Apache-2.0 BSD BSD-2-Clause BSD-3-Clause ISC)
  @spellings %{
    "Apache 2.0" => "Apache-2.0",
    "Apache v2.0" => "Apache-2.0",
    "BSD 2-Clause" => "BSD-2-Clause"
  }

  # What a GPL-3.0 project can include. GPL-2.0 without "or later" cannot be
  # combined with it. AGPL is left out on purpose: it reaches software that is
  # only served over a network, which is how this application runs.
  @copyleft ~w(GPL-2.0-or-later GPL-3.0 GPL-3.0-only GPL-3.0-or-later)
  @allowed @permissive ++ @copyleft

  setup_all do
    lock =
      for [package, source] <-
            Regex.scan(~r/^  "(\w+)": \{:(\w+)/m, File.read!("mix.lock"), capture: :all_but_first),
          into: %{},
          do: {String.to_atom(package), source}

    %{lock: lock}
  end

  test "no refused package is locked", %{lock: lock} do
    for {package, why} <- @refused do
      refute is_map_key(lock, package), "#{package} is not used here: #{why}"
    end
  end

  test "every Hex package has an allowed license", %{lock: lock} do
    offenders =
      for {package, "hex"} <- lock,
          licenses = licenses(package),
          licenses == [] or Enum.any?(licenses, &(&1 not in @allowed)),
          do: {package, licenses}

    assert offenders == [],
           "dependencies must be MIT, Apache-2.0, BSD, ISC, or GPL-3.0 compatible GPL licensed"
  end

  # A package locked for another environment may not be fetched here.
  defp licenses(package) do
    case :file.consult("deps/#{package}/hex_metadata.config") do
      {:ok, metadata} ->
        {"licenses", licenses} = List.keyfind(metadata, "licenses", 0, {"licenses", []})
        Enum.map(licenses, &Map.get(@spellings, &1, &1))

      {:error, :enoent} ->
        nil
    end
  end
end
