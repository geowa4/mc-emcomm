defmodule McEmcommWeb.AdminLive.DocumentIndexTest do
  use McEmcommWeb.ConnCase, async: true

  import Mox
  import Phoenix.LiveViewTest

  alias McEmcomm.Content
  alias McEmcomm.McEmcommFixtures
  alias McEmcomm.StorageMock

  setup :verify_on_exit!

  setup %{conn: conn} do
    scope = McEmcommFixtures.admin_scope_fixture()
    %{conn: log_in_user(conn, scope.user)}
  end

  test "uploading a document, then toggling active and deleting it", %{conn: conn} do
    {:ok, lv, _html} = live(conn, ~p"/admin/documents")

    expect(StorageMock, :presign_upload, fn key, _content_type ->
      %{url: "https://bucket.example.com/upload", fields: %{"key" => key}}
    end)

    file =
      file_input(lv, "#document-form", :file, [
        %{name: "net-script.pdf", content: "script contents", type: "application/pdf"}
      ])

    render_upload(file, "net-script.pdf")

    html =
      lv
      |> element("#document-form")
      |> render_submit(%{"title" => "Net Control Script"})

    assert html =~ "Net Control Script"
    assert [document] = Content.list_documents(members_only_allowed: true)
    assert document.filename == "net-script.pdf"
    assert document.members_only == true

    html = lv |> element("button", "Deactivate") |> render_click()
    assert Content.get_document!(document.id).active == false
    assert html =~ "Activate"

    lv |> element("button", "Delete") |> render_click()
    assert Content.list_documents(members_only_allowed: true) == []
  end

  test "choosing a file keeps Members only unchecked", %{conn: conn} do
    {:ok, lv, _html} = live(conn, ~p"/admin/documents")
    members_only = "#document-form input[name='members_only']"
    assert has_element?(lv, members_only <> "[checked]")

    expect(StorageMock, :presign_upload, fn key, _content_type ->
      %{url: "https://bucket.example.com/upload", fields: %{"key" => key}}
    end)

    # An unchecked box is left out of what the browser submits.
    lv |> element("#document-form") |> render_change(%{"title" => "Flyer", "members_only" => nil})
    refute has_element?(lv, members_only <> "[checked]")

    lv
    |> file_input("#document-form", :file, [
      %{name: "flyer.pdf", content: "flyer", type: "application/pdf"}
    ])
    |> render_upload("flyer.pdf")

    refute has_element?(lv, members_only <> "[checked]")

    lv |> element("#document-form") |> render_submit(%{"title" => "Flyer"})
    assert [%{title: "Flyer", members_only: false}] = Content.list_documents()

    # The next document starts from the default again.
    assert has_element?(lv, members_only <> "[checked]")
  end

  test "the title is kept until the document is uploaded, then emptied", %{conn: conn} do
    {:ok, lv, _html} = live(conn, ~p"/admin/documents")
    title = "#document-form input[name='title']"

    expect(StorageMock, :presign_upload, fn key, _content_type ->
      %{url: "https://bucket.example.com/upload", fields: %{"key" => key}}
    end)

    # The browser is only told to empty a field that the server rendered filled.
    lv |> element("#document-form") |> render_change(%{"title" => "Flyer"})
    assert has_element?(lv, title <> "[value='Flyer']")

    lv |> element("#document-form") |> render_submit(%{"title" => "Flyer"})
    assert has_element?(lv, title <> "[value='Flyer']")

    lv
    |> file_input("#document-form", :file, [
      %{name: "flyer.pdf", content: "flyer", type: "application/pdf"}
    ])
    |> render_upload("flyer.pdf")

    lv |> element("#document-form") |> render_submit(%{"title" => "Flyer"})
    assert [%{title: "Flyer"}] = Content.list_documents(members_only_allowed: true)
    refute has_element?(lv, title <> "[value='Flyer']")
  end
end
