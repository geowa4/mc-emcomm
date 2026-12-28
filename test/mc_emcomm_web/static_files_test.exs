defmodule McEmcommWeb.StaticFilesTest do
  use McEmcommWeb.ConnCase, async: true

  # Production links to the names `phx.digest` generates. Tests and development
  # do not digest, so each file is copied to such a name for its request.
  for file <- McEmcommWeb.static_paths(), Path.extname(file) != "" do
    test "#{file} is served under its digested name", %{conn: conn} do
      static = Application.app_dir(:mc_emcomm, "priv/static")
      extension = Path.extname(unquote(file))
      hash = Base.encode16(:crypto.strong_rand_bytes(16), case: :lower)
      digested = "#{Path.rootname(unquote(file))}-#{hash}#{extension}"

      copy = Path.join(static, digested)
      on_exit(fn -> File.rm(copy) end)
      File.cp!(Path.join(static, unquote(file)), copy)

      conn = get(conn, "/#{digested}?vsn=d")
      assert response(conn, 200) == File.read!(copy)
    end
  end
end
