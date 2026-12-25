defmodule McEmcommWeb.AdminLive.DocumentIndex do
  use McEmcommWeb, :live_view

  alias McEmcomm.Content
  alias McEmcomm.Content.Document
  alias McEmcomm.Storage

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(
       page_title: "Documents",
       documents: Content.list_documents(members_only_allowed: true),
       form: to_form(Content.change_document(%Document{})),
       title: "",
       members_only: true
     )
     |> allow_upload(:file, accept: :any, max_entries: 1, external: &presign_entry/2)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active_net={@active_net}>
      <.header>Documents</.header>

      <form id="document-form" phx-change="validate" phx-submit="save" class="max-w-md mb-6">
        <.input name="title" label="Title" value={@title} required />
        <div class="fieldset mb-2">
          <.upload_field upload={@uploads.file} label="File" />
        </div>
        <label class="label mt-2">
          <input
            type="checkbox"
            name="members_only"
            value="true"
            class="checkbox checkbox-sm"
            checked={@members_only}
          /> Members only
        </label>
        <.button class="btn btn-primary mt-2">Upload document</.button>
      </form>

      <.table id="documents" rows={@documents}>
        <:col :let={d} label="Title">{d.title}</:col>
        <:col :let={d} label="Filename">{d.filename}</:col>
        <:col :let={d} label="Members only">{d.members_only}</:col>
        <:col :let={d} label="Active">{d.active}</:col>
        <:action :let={d}>
          <button
            type="button"
            class="link link-hover"
            phx-click="toggle_active"
            phx-value-id={d.id}
            aria-label={"#{if d.active, do: "Deactivate", else: "Activate"} #{d.title}"}
          >
            {if d.active, do: "Deactivate", else: "Activate"}
          </button>
        </:action>
        <:action :let={d}>
          <button
            type="button"
            class="link link-hover"
            phx-click="delete"
            phx-value-id={d.id}
            data-confirm="Delete this document?"
            aria-label={"Delete #{d.title}"}
          >Delete</button>
        </:action>
      </.table>
    </Layouts.app>
    """
  end

  @impl true
  # Choosing a file renders the form again, so the box has to show what was
  # submitted: a document meant for the public must not turn members-only. The
  # title is tracked so that emptying it after an upload reaches the browser.
  def handle_event("validate", params, socket) do
    {:noreply,
     assign(socket, title: params["title"], members_only: params["members_only"] == "true")}
  end

  def handle_event("save", params, socket) do
    uploaded =
      consume_uploaded_entries(socket, :file, fn %{key: key}, entry ->
        {:ok, %{key: key, filename: entry.client_name, content_type: entry.client_type}}
      end)

    case uploaded do
      [%{key: key, filename: filename, content_type: content_type}] ->
        attrs = %{
          title: params["title"],
          key: key,
          filename: filename,
          content_type: content_type,
          members_only: params["members_only"] == "true"
        }

        case Content.create_document(attrs) do
          {:ok, _} ->
            {:noreply,
             assign(socket,
               documents: Content.list_documents(members_only_allowed: true),
               form: to_form(Content.change_document(%Document{})),
               title: "",
               members_only: true
             )}

          {:error, changeset} ->
            {:noreply, assign(socket, form: to_form(changeset))}
        end

      [] ->
        {:noreply, put_flash(socket, :error, "Choose a file first.")}
    end
  end

  def handle_event("toggle_active", %{"id" => id}, socket) do
    document = Content.get_document!(id)
    Content.update_document(document, %{active: !document.active})
    {:noreply, assign(socket, documents: Content.list_documents(members_only_allowed: true))}
  end

  def handle_event("delete", %{"id" => id}, socket) do
    Content.get_document!(id) |> Content.delete_document()
    {:noreply, assign(socket, documents: Content.list_documents(members_only_allowed: true))}
  end

  defp presign_entry(entry, socket) do
    key = Storage.build_key("documents", entry.client_name)
    presigned = Storage.presign_upload(key, entry.client_type)
    meta = %{uploader: "S3", key: key, url: presigned.url, fields: presigned.fields}
    {:ok, meta, socket}
  end
end
