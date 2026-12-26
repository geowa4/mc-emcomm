defmodule McEmcommWeb.UserLive.Registration do
  use McEmcommWeb, :live_view

  require Logger

  alias McEmcomm.Accounts
  alias McEmcomm.Accounts.User
  alias McEmcomm.Callsigns
  alias McEmcomm.Callsigns.License
  alias McEmcomm.MCP.RateLimiter
  alias McEmcomm.Members
  alias McEmcomm.Members.Member
  alias McEmcomm.Repo

  @types %{email: :string, name: :string, call_sign: :string}

  # For all visitors together: anyone can reach this page, and a lookup calls
  # a third party (§34).
  @lookups_per_minute 30

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active_net={@active_net}>
      <div class="mx-auto max-w-sm">
        <div class="text-center">
          <.header>
            Register for an account
            <:subtitle>
              Already registered?
              <.link navigate={~p"/users/log-in"} class="font-semibold text-brand hover:underline">
                Log in
              </.link>
              to your account now.
            </:subtitle>
          </.header>
        </div>

        <.form for={@form} id="registration_form" phx-submit="save" phx-change="validate">
          <.input
            field={@form[:email]}
            type="email"
            label="Email"
            autocomplete="username"
            spellcheck="false"
            required
            phx-mounted={JS.focus()}
          />
          <.input field={@form[:name]} type="text" label="Full name" required />
          <.input
            field={@form[:call_sign]}
            type="text"
            label="Call sign (optional)"
            autocomplete="off"
            phx-debounce="blur"
          />
          <div aria-live="polite">
            <p
              :if={hint = call_sign_hint(@lookup)}
              id="registration-callsign-hint"
              class="text-sm text-base-content/60 mb-2"
            >
              {hint}
            </p>
          </div>
          <p class="text-sm text-base-content/60">
            Your account starts as <strong>pending</strong> until an EmComm admin approves it.
          </p>

          <.button phx-disable-with="Creating account..." class="btn btn-primary w-full">
            Create an account
          </.button>
        </.form>
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, %{assigns: %{current_scope: %{user: user}}} = socket)
      when not is_nil(user) do
    {:ok, redirect(socket, to: McEmcommWeb.UserAuth.signed_in_path(socket))}
  end

  def mount(_params, _session, socket) do
    socket =
      assign(socket,
        page_title: "Register",
        meta_description:
          "Apply for membership in Monroe County ARES/RACES. Open to all licensed Amateur " <>
            "Radio operators committed to public service.",
        lookup: nil
      )

    {:ok, assign_form(socket, registration_changeset(%{})), temporary_assigns: [form: nil]}
  end

  @impl true
  def handle_event("save", %{"user" => user_params}, socket) do
    case register(user_params) do
      {:ok, user, email} ->
        {:noreply,
         socket
         |> flash_confirmation_delivery(user, email)
         |> push_navigate(to: ~p"/users/log-in")}

      {:error, changeset} ->
        {:noreply, assign_form(socket, %{changeset | action: :insert})}
    end
  end

  def handle_event("validate", %{"user" => user_params}, socket) do
    changeset = user_params |> registration_changeset() |> Map.put(:action, :validate)
    {:noreply, socket |> assign_form(changeset) |> check_call_sign(user_params["call_sign"])}
  end

  @impl true
  def handle_async(:call_sign, result, socket) do
    case {result, socket.assigns.lookup} do
      {{:ok, {call_sign, answer}}, {call_sign, :loading}} ->
        {:noreply, assign(socket, lookup: {call_sign, answer})}

      _superseded_or_failed ->
        {:noreply, socket}
    end
  end

  # A hint that the call sign may be mistyped (§34). It says only what license
  # records say, never anything about who has an account here.
  defp check_call_sign(socket, input) do
    call_sign = Callsigns.normalize(input)

    cond do
      is_nil(call_sign) ->
        assign(socket, lookup: nil)

      match?({^call_sign, _answer}, socket.assigns.lookup) ->
        socket

      RateLimiter.check(:anonymous_callsign_lookup, @lookups_per_minute) == :ok ->
        socket
        |> assign(lookup: {call_sign, :loading})
        |> start_async(:call_sign, fn -> {call_sign, Callsigns.identify(call_sign)} end)

      true ->
        assign(socket, lookup: nil)
    end
  end

  # Nothing while loading, and nothing when the records could not be checked.
  defp call_sign_hint({call_sign, {:ok, license}}) do
    if License.expired?(license),
      do:
        "License records show #{call_sign} expired on #{license.expires_on}. You can still register.",
      else: "#{call_sign} is in license records."
  end

  defp call_sign_hint({call_sign, :not_found}),
    do: "#{call_sign} isn't in license records. Check for a typo; you can still register."

  defp call_sign_hint(_lookup), do: nil

  defp registration_changeset(params) do
    {Map.new(@types, fn {field, _type} -> {field, nil} end), @types}
    |> Ecto.Changeset.cast(params, Map.keys(@types))
    |> Ecto.Changeset.validate_required([:email, :name])
    |> Ecto.Changeset.validate_format(:email, ~r/^[^@,;\s]+@[^@,;\s]+$/,
      message: "must have the @ sign and no spaces"
    )
  end

  # The answer must be the same whether or not the address already has an
  # account, so everything that can fail is checked before looking it up. An
  # existing holder is simply mailed a login link.
  defp register(params) do
    changeset = registration_changeset(params)

    with {:ok, data} <- Ecto.Changeset.apply_action(changeset, :insert),
         :ok <- check_fields(changeset, data) do
      case Accounts.get_user_by_email(data.email) do
        nil -> create_account(changeset, data)
        user -> {:ok, user, data.email}
      end
    end
  end

  defp check_fields(changeset, data) do
    user = User.email_changeset(%User{}, %{email: data.email}, validate_unique: false)

    member =
      Member.registration_changeset(%Member{}, %{
        user_id: 0,
        name: data.name,
        call_sign: data[:call_sign]
      })

    case user.errors ++ member.errors do
      [] -> :ok
      errors -> {:error, %{changeset | errors: errors, valid?: false, action: :insert}}
    end
  end

  defp create_account(changeset, data) do
    # A call sign someone else holds is dropped rather than reported: an error
    # here would let a second attempt reveal whether the first address was new.
    call_sign = unclaimed_call_sign(data[:call_sign])

    Ecto.Multi.new()
    |> Ecto.Multi.insert(:user, User.email_changeset(%User{}, %{email: data.email}))
    |> Ecto.Multi.insert(:member, fn %{user: user} ->
      Member.registration_changeset(%Member{}, %{
        user_id: user.id,
        name: data.name,
        call_sign: call_sign
      })
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{user: user}} ->
        :ok = Members.notify_new_member_registered(user)
        {:ok, user, data.email}

      {:error, _step, failed, _changes} ->
        {:error, %{changeset | errors: failed.errors, valid?: false, action: :insert}}
    end
  end

  defp unclaimed_call_sign(nil), do: nil

  defp unclaimed_call_sign(call_sign) do
    normalized = call_sign |> String.trim() |> String.upcase()
    unless Repo.get_by(Member, call_sign: normalized), do: normalized
  end

  defp assign_form(socket, %Ecto.Changeset{} = changeset) do
    form = to_form(changeset, as: "user")
    assign(socket, form: form)
  end

  # A mail outage must not crash the LiveView: say how to get a link later.
  defp flash_confirmation_delivery(socket, user, email) do
    case Accounts.deliver_login_instructions(user, &url(~p"/users/log-in/#{&1}"), to: email) do
      {:ok, _email} ->
        put_flash(
          socket,
          :info,
          "An email was sent to #{email}, please access it to confirm your account."
        )

      {:error, reason} ->
        Logger.error(
          "Could not deliver confirmation instructions for user #{user.id}: #{inspect(reason)}"
        )

        put_flash(
          socket,
          :error,
          "The confirmation email could not be sent. " <>
            "Request a login link from the login page to try again."
        )
    end
  end
end
