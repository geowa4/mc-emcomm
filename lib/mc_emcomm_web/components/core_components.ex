defmodule McEmcommWeb.CoreComponents do
  @moduledoc """
  Provides core UI components.

  At first glance, this module may seem daunting, but its goal is to provide
  core building blocks for your application, such as tables, forms, and
  inputs. The components consist mostly of markup and are well-documented
  with doc strings and declarative assigns. You may customize and style
  them in any way you want, based on your application growth and needs.

  The foundation for styling is Tailwind CSS, a utility-first CSS framework,
  augmented with daisyUI, a Tailwind CSS plugin that provides UI components
  and themes. Here are useful references:

    * [daisyUI](https://daisyui.com/docs/intro/) - a good place to get
      started and see the available components.

    * [Tailwind CSS](https://tailwindcss.com) - the foundational framework
      we build on. You will use it for layout, sizing, flexbox, grid, and
      spacing.

    * [Heroicons](https://heroicons.com) - see `icon/1` for usage.

    * [Phoenix.Component](https://phoenix-live-view.hexdocs.pm/Phoenix.Component.html) -
      the component system used by Phoenix. Some components, such as `<.link>`
      and `<.form>`, are defined there.

  """
  use Phoenix.Component
  use Gettext, backend: McEmcommWeb.Gettext

  alias Phoenix.LiveView.JS

  @doc """
  Renders flash notices.

  ## Examples

      <.flash kind={:info} flash={@flash} />
      <.flash
        id="welcome-back"
        kind={:info}
        phx-mounted={show("#welcome-back") |> JS.remove_attribute("hidden")}
        hidden
      >
        Welcome Back!
      </.flash>
  """
  attr :id, :string, doc: "the optional id of flash container"
  attr :flash, :map, default: %{}, doc: "the map of flash messages to display"
  attr :title, :string, default: nil
  attr :kind, :atom, values: [:info, :error], doc: "used for styling and flash lookup"
  attr :rest, :global, doc: "the arbitrary HTML attributes to add to the flash container"

  slot :inner_block, doc: "the optional inner block that renders the flash message"

  def flash(assigns) do
    assigns = assign_new(assigns, :id, fn -> "flash-#{assigns.kind}" end)

    ~H"""
    <div
      :if={msg = render_slot(@inner_block) || Phoenix.Flash.get(@flash, @kind)}
      id={@id}
      phx-click={JS.push("lv:clear-flash", value: %{key: @kind}) |> hide("##{@id}")}
      role="alert"
      class="toast toast-top toast-end z-50"
      {@rest}
    >
      <div class={[
        "alert w-80 sm:w-96 max-w-80 sm:max-w-96 text-wrap",
        @kind == :info && "alert-info",
        @kind == :error && "alert-error"
      ]}>
        <.icon :if={@kind == :info} name="hero-information-circle" class="size-5 shrink-0" />
        <.icon :if={@kind == :error} name="hero-exclamation-circle" class="size-5 shrink-0" />
        <div>
          <p :if={@title} class="font-semibold">{@title}</p>
          <p>{msg}</p>
        </div>
        <div class="flex-1" />
        <button type="button" class="group self-start cursor-pointer" aria-label={gettext("close")}>
          <.icon name="hero-x-mark" class="size-5 opacity-40 group-hover:opacity-70" />
        </button>
      </div>
    </div>
    """
  end

  @doc """
  Renders a button with navigation support.

  ## Examples

      <.button>Send!</.button>
      <.button phx-click="go" variant="primary">Send!</.button>
      <.button navigate={~p"/"}>Home</.button>
  """
  attr :rest, :global, include: ~w(href navigate patch method download name value disabled form)
  attr :class, :any
  attr :variant, :string, values: ~w(primary)
  slot :inner_block, required: true

  def button(%{rest: rest} = assigns) do
    variants = %{"primary" => "btn-primary", nil => "btn-primary btn-soft"}

    assigns =
      assign_new(assigns, :class, fn ->
        ["btn", Map.fetch!(variants, assigns[:variant])]
      end)

    if rest[:href] || rest[:navigate] || rest[:patch] do
      ~H"""
      <.link class={@class} {@rest}>
        {render_slot(@inner_block)}
      </.link>
      """
    else
      ~H"""
      <button class={@class} {@rest}>
        {render_slot(@inner_block)}
      </button>
      """
    end
  end

  @doc """
  Renders an input with label and error messages.

  A `Phoenix.HTML.FormField` may be passed as argument,
  which is used to retrieve the input name, id, and values.
  Otherwise all attributes may be passed explicitly.

  ## Types

  This function accepts all HTML input types, considering that:

    * You may also set `type="select"` to render a `<select>` tag

    * `type="checkbox"` is used exclusively to render boolean values

    * For live file uploads, see `Phoenix.Component.live_file_input/1`

  See https://developer.mozilla.org/en-US/docs/Web/HTML/Element/input
  for more information. Unsupported types, such as radio, are best
  written directly in your templates.

  ## Examples

  ```heex
  <.input field={@form[:email]} type="email" />
  <.input name="my-input" errors={["oh no!"]} />
  ```

  ## Select type

  When using `type="select"`, you must pass the `options` and optionally
  a `value` to mark which option should be preselected.

  ```heex
  <.input field={@form[:user_type]} type="select" options={["Admin": "admin", "User": "user"]} />
  ```

  For more information on what kind of data can be passed to `options` see
  [`options_for_select`](https://phoenix-html.hexdocs.pm/Phoenix.HTML.Form.html#options_for_select/2).
  """
  attr :id, :any, default: nil
  attr :name, :any
  attr :label, :string, default: nil
  attr :value, :any

  attr :type, :string,
    default: "text",
    values: ~w(checkbox color date datetime-local email file month number password
               search select tel text textarea time url week hidden)

  attr :field, Phoenix.HTML.FormField,
    doc: "a form field struct retrieved from the form, for example: @form[:email]"

  attr :errors, :list, default: []
  attr :checked, :boolean, doc: "the checked flag for checkbox inputs"
  attr :prompt, :string, default: nil, doc: "the prompt for select inputs"
  attr :options, :list, doc: "the options to pass to Phoenix.HTML.Form.options_for_select/2"
  attr :multiple, :boolean, default: false, doc: "the multiple flag for select inputs"
  attr :class, :any, default: nil, doc: "the input class to use over defaults"
  attr :error_class, :any, default: nil, doc: "the input error class to use over defaults"

  attr :rest, :global,
    include: ~w(accept autocomplete capture cols disabled form inputmode list max maxlength min
                minlength multiple pattern placeholder readonly required rows size step)

  def input(%{field: %Phoenix.HTML.FormField{} = field} = assigns) do
    errors = if Phoenix.Component.used_input?(field), do: field.errors, else: []

    assigns
    |> assign(field: nil, id: assigns.id || field.id)
    |> assign(:errors, Enum.map(errors, &translate_error(&1)))
    |> assign_new(:name, fn -> if assigns.multiple, do: field.name <> "[]", else: field.name end)
    |> assign_new(:value, fn -> field.value end)
    |> input()
  end

  def input(%{type: "hidden"} = assigns) do
    ~H"""
    <input type="hidden" id={@id} name={@name} value={@value} {@rest} />
    """
  end

  def input(%{type: "checkbox"} = assigns) do
    assigns =
      assign_new(assigns, :checked, fn ->
        Phoenix.HTML.Form.normalize_value("checkbox", assigns[:value])
      end)

    ~H"""
    <div class="fieldset mb-2">
      <label for={@id}>
        <input
          type="hidden"
          name={@name}
          value="false"
          disabled={@rest[:disabled]}
          form={@rest[:form]}
        />
        <span class="label">
          <input
            type="checkbox"
            id={@id}
            name={@name}
            value="true"
            checked={@checked}
            class={@class || "checkbox checkbox-sm"}
            aria-invalid={@errors != [] && "true"}
            aria-describedby={error_ids(@id, @errors)}
            {@rest}
          />{@label}
        </span>
      </label>
      <.error :for={{msg, index} <- Enum.with_index(@errors)} id={error_id(@id, index)}>
        {msg}
      </.error>
    </div>
    """
  end

  def input(%{type: "select"} = assigns) do
    ~H"""
    <div class="fieldset mb-2">
      <label for={@id}>
        <span :if={@label} class="label mb-1">{@label}</span>
        <select
          id={@id}
          name={@name}
          class={[@class || "w-full select", @errors != [] && (@error_class || "select-error")]}
          multiple={@multiple}
          aria-invalid={@errors != [] && "true"}
          aria-describedby={error_ids(@id, @errors)}
          {@rest}
        >
          <option :if={@prompt} value="">{@prompt}</option>
          {Phoenix.HTML.Form.options_for_select(@options, @value)}
        </select>
      </label>
      <.error :for={{msg, index} <- Enum.with_index(@errors)} id={error_id(@id, index)}>
        {msg}
      </.error>
    </div>
    """
  end

  def input(%{type: "textarea"} = assigns) do
    ~H"""
    <div class="fieldset mb-2">
      <label for={@id}>
        <span :if={@label} class="label mb-1">{@label}</span>
        <textarea
          id={@id}
          name={@name}
          class={[
            @class || "w-full textarea",
            @errors != [] && (@error_class || "textarea-error")
          ]}
          aria-invalid={@errors != [] && "true"}
          aria-describedby={error_ids(@id, @errors)}
          {@rest}
        >{Phoenix.HTML.Form.normalize_value("textarea", @value)}</textarea>
      </label>
      <.error :for={{msg, index} <- Enum.with_index(@errors)} id={error_id(@id, index)}>
        {msg}
      </.error>
    </div>
    """
  end

  # Password inputs get a show/hide toggle. The toggle is a pure client-side
  # JS command, so it survives LiveView patches (phx-change re-renders) and
  # never sends the password anywhere it would not already go.
  def input(%{type: "password"} = assigns) do
    ~H"""
    <div class="fieldset mb-2">
      <label :if={@label} for={@id} class="label mb-1">{@label}</label>
      <div class="join w-full">
        <input
          type="password"
          name={@name}
          id={@id}
          value={Phoenix.HTML.Form.normalize_value(@type, @value)}
          class={[
            @class || "w-full input join-item",
            @errors != [] && (@error_class || "input-error")
          ]}
          aria-invalid={@errors != [] && "true"}
          aria-describedby={error_ids(@id, @errors)}
          {@rest}
        />
        <button
          type="button"
          id={"#{@id}-toggle"}
          class="btn btn-soft join-item"
          aria-label="Show password"
          aria-pressed="false"
          aria-controls={@id}
          phx-click={toggle_password_visibility(@id)}
        >
          <span id={"#{@id}-toggle-show"}><.icon name="hero-eye" class="size-5" /></span>
          <span id={"#{@id}-toggle-hide"} class="hidden">
            <.icon name="hero-eye-slash" class="size-5" />
          </span>
        </button>
      </div>
      <.error :for={{msg, index} <- Enum.with_index(@errors)} id={error_id(@id, index)}>
        {msg}
      </.error>
    </div>
    """
  end

  # All other inputs text, datetime-local, url, etc. are handled here...
  def input(assigns) do
    ~H"""
    <div class="fieldset mb-2">
      <label for={@id}>
        <span :if={@label} class="label mb-1">{@label}</span>
        <input
          type={@type}
          name={@name}
          id={@id}
          value={Phoenix.HTML.Form.normalize_value(@type, @value)}
          class={[
            @class || "w-full input",
            @errors != [] && (@error_class || "input-error")
          ]}
          aria-invalid={@errors != [] && "true"}
          aria-describedby={error_ids(@id, @errors)}
          {@rest}
        />
      </label>
      <.error :for={{msg, index} <- Enum.with_index(@errors)} id={error_id(@id, index)}>
        {msg}
      </.error>
    </div>
    """
  end

  defp toggle_password_visibility(id) do
    JS.toggle_attribute({"type", "text", "password"}, to: "##{id}")
    |> JS.toggle_attribute({"aria-label", "Hide password", "Show password"})
    |> JS.toggle_attribute({"aria-pressed", "true", "false"})
    |> JS.toggle_class("hidden", to: "##{id}-toggle-show")
    |> JS.toggle_class("hidden", to: "##{id}-toggle-hide")
  end

  # Helper used by inputs to generate form errors
  attr :id, :string, default: nil
  slot :inner_block, required: true

  defp error(assigns) do
    ~H"""
    <p id={@id} class="mt-1.5 flex gap-2 items-center text-sm text-error">
      <.icon name="hero-exclamation-circle" class="size-5" />
      {render_slot(@inner_block)}
    </p>
    """
  end

  # Error paragraphs carry ids so the input can name them in
  # aria-describedby; both are nil when there is no input id to build from.
  defp error_id(nil, _index), do: nil
  defp error_id(input_id, index), do: "#{input_id}-error-#{index}"

  defp error_ids(nil, _errors), do: nil
  defp error_ids(_input_id, []), do: nil

  defp error_ids(input_id, errors) do
    errors
    |> Enum.with_index()
    |> Enum.map_join(" ", fn {_msg, index} -> error_id(input_id, index) end)
  end

  @doc """
  Renders a header with title.
  """
  slot :inner_block, required: true
  slot :subtitle
  slot :actions

  def header(assigns) do
    ~H"""
    <header class={[
      @actions != [] && "flex flex-wrap items-center justify-between gap-x-6 gap-y-2",
      "pb-4"
    ]}>
      <div>
        <h1 class="text-lg font-semibold leading-8">
          {render_slot(@inner_block)}
        </h1>
        <p :if={@subtitle != []} class="text-sm text-base-content/60">
          {render_slot(@subtitle)}
        </p>
      </div>
      <div class="flex-none">{render_slot(@actions)}</div>
    </header>
    """
  end

  @doc """
  Renders a table with generic styling.

  ## Examples

      <.table id="users" rows={@users}>
        <:col :let={user} label="id">{user.id}</:col>
        <:col :let={user} label="username">{user.username}</:col>
      </.table>
  """
  attr :id, :string, required: true
  attr :rows, :list, required: true
  attr :row_id, :any, default: nil, doc: "the function for generating the row id"
  attr :row_click, :any, default: nil, doc: "the function for handling phx-click on each row"

  attr :row_item, :any,
    default: &Function.identity/1,
    doc: "the function for mapping each row before calling the :col and :action slots"

  attr :stacked, :boolean,
    default: false,
    doc: "below `sm`, show each row as a block of labelled fields instead of scrolling sideways"

  slot :col, required: true do
    attr :label, :string
  end

  slot :action, doc: "the slot for showing user actions in the last table column"

  def table(assigns) do
    assigns =
      with %{rows: %Phoenix.LiveView.LiveStream{}} <- assigns do
        assign(assigns, row_id: assigns.row_id || fn {id, _item} -> id end)
      end

    ~H"""
    <div class="overflow-x-auto">
      <table class="table table-zebra">
        <thead class={@stacked && "max-sm:sr-only"}>
          <tr>
            <th :for={col <- @col} scope="col">{col[:label]}</th>
            <th :if={@action != []} scope="col">
              <span class="sr-only">{gettext("Actions")}</span>
            </th>
          </tr>
        </thead>
        <tbody id={@id} phx-update={is_struct(@rows, Phoenix.LiveView.LiveStream) && "stream"}>
          <tr
            :for={row <- @rows}
            id={@row_id && @row_id.(row)}
            class={@stacked && "max-sm:block max-sm:py-2"}
          >
            <td
              :for={col <- @col}
              phx-click={@row_click && @row_click.(row)}
              data-label={@stacked && col[:label]}
              class={[
                @row_click && "hover:cursor-pointer",
                @stacked &&
                  "max-sm:block max-sm:py-1 max-sm:before:block max-sm:before:font-semibold max-sm:before:content-[attr(data-label)]"
              ]}
            >
              {render_slot(col, @row_item.(row))}
            </td>
            <td :if={@action != []} class="w-0 font-semibold">
              <div class="flex gap-4">
                <%= for action <- @action do %>
                  {render_slot(action, @row_item.(row))}
                <% end %>
              </div>
            </td>
          </tr>
        </tbody>
      </table>
    </div>
    """
  end

  @doc """
  Renders a data list.

  ## Examples

      <.list>
        <:item title="Title">{@post.title}</:item>
        <:item title="Views">{@post.views}</:item>
      </.list>
  """
  slot :item, required: true do
    attr :title, :string, required: true
  end

  def list(assigns) do
    ~H"""
    <ul class="list">
      <li :for={item <- @item} class="list-row">
        <div class="list-col-grow">
          <div class="font-bold">{item.title}</div>
          <div>{render_slot(item)}</div>
        </div>
      </li>
    </ul>
    """
  end

  @doc """
  Renders a modal dialog.

  The dialog is opened with the native `showModal()` by the `Modal` hook, so
  focus is trapped inside it, Escape closes it, and focus returns to the
  element that opened it when it leaves the page. Closing (Escape, the
  backdrop, or any button wired to `@on_close`) pushes the `@on_close` event
  to the LiveView, which is expected to stop rendering the dialog.

  ## Examples

      <.modal :if={@editing} id="edit-modal" title="Edit item" on_close="cancel">
        <.form ...>...</.form>
      </.modal>
  """
  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :on_close, :string, required: true, doc: "the LiveView event pushed when the dialog closes"
  attr :rest, :global
  slot :inner_block, required: true

  def modal(assigns) do
    ~H"""
    <dialog
      id={@id}
      class="modal"
      phx-hook="Modal"
      data-on-close={@on_close}
      aria-labelledby={"#{@id}-title"}
      {@rest}
    >
      <div class="modal-box">
        <h2 id={"#{@id}-title"} class="text-lg font-semibold mb-2">{@title}</h2>
        {render_slot(@inner_block)}
      </div>
      <button type="button" class="modal-backdrop" phx-click={@on_close} aria-label={gettext("Close")}></button>
    </dialog>
    """
  end

  @doc """
  Screen-reader-only note for links that open in a new tab, placed inside the
  link text so the surprise is announced with the link name.

  ## Examples

      <a href="https://example.com" target="_blank" rel="noopener">
        Example <.new_tab_note />
      </a>
  """
  def new_tab_note(assigns) do
    ~H"""
    <span class="sr-only">{gettext("(opens in a new tab)")}</span>
    """
  end

  @doc """
  Renders a [Heroicon](https://heroicons.com).

  Heroicons come in three styles – outline, solid, and mini.
  By default, the outline style is used, but solid and mini may
  be applied by using the `-solid` and `-mini` suffix.

  You can customize the size and colors of the icons by setting
  width, height, and background color classes.

  Icons are extracted from the `deps/heroicons` directory and bundled within
  your compiled app.css by the plugin in `assets/vendor/heroicons.js`.

  ## Examples

      <.icon name="hero-x-mark" />
      <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
  """
  attr :name, :string, required: true
  attr :class, :any, default: "size-4"

  def icon(%{name: "hero-" <> _} = assigns) do
    ~H"""
    <span class={[@name, @class]} aria-hidden="true" />
    """
  end

  ## JS Commands

  def show(js \\ %JS{}, selector) do
    JS.show(js,
      to: selector,
      time: 300,
      transition:
        {"transition-all ease-out duration-300",
         "opacity-0 translate-y-4 sm:translate-y-0 sm:scale-95",
         "opacity-100 translate-y-0 sm:scale-100"}
    )
  end

  def hide(js \\ %JS{}, selector) do
    JS.hide(js,
      to: selector,
      time: 200,
      transition:
        {"transition-all ease-in duration-200", "opacity-100 translate-y-0 sm:scale-100",
         "opacity-0 translate-y-4 sm:translate-y-0 sm:scale-95"}
    )
  end

  @doc """
  Translates an error message using gettext.
  """
  def translate_error({msg, opts}) do
    # When using gettext, we typically pass the strings we want
    # to translate as a static argument:
    #
    #     # Translate the number of files with plural rules
    #     dngettext("errors", "1 file", "%{count} files", count)
    #
    # However the error messages in our forms and APIs are generated
    # dynamically, so we need to translate them by calling Gettext
    # with our gettext backend as first argument. Translations are
    # available in the errors.po file (as we use the "errors" domain).
    if count = opts[:count] do
      Gettext.dngettext(McEmcommWeb.Gettext, "errors", msg, msg, count, opts)
    else
      Gettext.dgettext(McEmcommWeb.Gettext, "errors", msg, opts)
    end
  end

  @doc """
  A labelled file picker that surfaces config- and entry-level upload errors
  beneath it and points the input at them, so a rejected file is announced
  rather than failing silently.
  """
  attr :upload, Phoenix.LiveView.UploadConfig, required: true
  attr :label, :string, required: true

  def upload_field(assigns) do
    errors =
      (upload_errors(assigns.upload) ++
         Enum.flat_map(assigns.upload.entries, &upload_errors(assigns.upload, &1)))
      |> Enum.uniq()
      |> Enum.map(&upload_error_message/1)

    assigns = assign(assigns, errors: errors, error_id: "#{assigns.upload.ref}-errors")

    ~H"""
    <label for={@upload.ref} class="label">{@label}</label>
    <.live_file_input
      upload={@upload}
      class={["file-input w-full", @errors != [] && "file-input-error"]}
      aria-invalid={@errors != [] && "true"}
      aria-describedby={@errors != [] && @error_id}
    />
    <p :if={@errors != []} id={@error_id} class="text-sm text-error">
      {Enum.join(@errors, " ")}
    </p>
    """
  end

  defp upload_error_message(:too_large), do: "That file is too large."
  defp upload_error_message(:too_many_files), do: "Choose a single file."
  defp upload_error_message(:not_accepted), do: "That file type is not accepted."
  defp upload_error_message(:external_client_failure), do: "The upload failed. Try again."
  defp upload_error_message(other), do: "Upload problem: #{inspect(other)}."

  @doc """
  Translates the errors for a field from a keyword list of errors.
  """
  def translate_errors(errors, field) when is_list(errors) do
    for {^field, {msg, opts}} <- errors, do: translate_error({msg, opts})
  end
end
