defmodule McEmcommWeb.LicenseSyncComponents do
  @moduledoc """
  Syncing a profile from license records (§34), shared by the member's profile
  and the admin members page: the comparison to review and the steps behind it.

  The page keeps the state in `@sync` and handles `choose_license_changes`,
  `accept_license_changes`, `cancel_license_sync`, and the `:license_sync`
  async result by calling the functions here. `@sync` is one of:

    * `nil`: nothing on screen
    * `{:loading, member_id}`
    * `{:error, message}`
    * `{:review, proposal, chosen, message}`: `chosen` lists the ticked
      fields, and `message` says why the last attempt to accept failed

  Values come from the proposal held on the server; an event only names fields.
  """
  use McEmcommWeb, :html

  import Phoenix.LiveView, only: [start_async: 3]

  alias McEmcomm.Callsigns.License
  alias McEmcomm.Members.LicenseSync
  alias McEmcomm.Members.Member
  alias McEmcommWeb.MapHelpers

  @doc "Looks the member up; `finish/2` takes the answer."
  def start(socket, member_id) do
    user = socket.assigns.current_scope.user

    socket
    |> assign(sync: {:loading, member_id})
    |> start_async(:license_sync, fn -> {member_id, LicenseSync.propose(member_id, user)} end)
  end

  def finish(socket, result) do
    case {result, socket.assigns.sync} do
      {{:ok, {member_id, {:ok, proposal}}}, {:loading, member_id}} ->
        # A location is shown to other members, so it is never preselected.
        chosen = for %{field: field} <- proposal.changes, field != :qth_point, do: field
        assign(socket, sync: {:review, proposal, chosen, nil})

      {{:ok, {member_id, {:error, reason}}}, {:loading, member_id}} ->
        assign(socket, sync: {:error, LicenseSync.message(reason)})

      {{:exit, _reason}, {:loading, _member_id}} ->
        assign(socket, sync: {:error, LicenseSync.message(:unavailable)})

      _cancelled_or_superseded ->
        socket
    end
  end

  @doc "Remembers the ticked fields, which a re-render would otherwise reset."
  def choose(socket, params) do
    case socket.assigns.sync do
      {:review, proposal, _chosen, _message} ->
        assign(socket, sync: {:review, proposal, chosen(params), nil})

      _nothing_on_screen ->
        socket
    end
  end

  @doc "Saves the ticked fields and takes the comparison down, or says why not."
  def accept(socket, params) do
    case socket.assigns.sync do
      {:review, proposal, _chosen, _message} ->
        chosen = chosen(params)

        case LicenseSync.accept(proposal, chosen) do
          {:ok, member} ->
            {:ok, member, chosen, assign(socket, sync: nil)}

          {:error, :nothing_chosen = reason} ->
            message = LicenseSync.message(reason)
            {:error, assign(socket, sync: {:review, proposal, chosen, message})}

          {:error, reason} ->
            {:error, assign(socket, sync: {:error, LicenseSync.message(reason)})}
        end

      _nothing_on_screen ->
        {:error, socket}
    end
  end

  defp chosen(params) do
    names = List.wrap(params["fields"])
    Enum.filter(LicenseSync.fields(), &(to_string(&1) in names))
  end

  @doc "Whether the comparison on screen has anything to accept."
  def changes?({:review, %{changes: [_ | _]}, _chosen, _message}), do: true
  def changes?(_sync), do: false

  attr :sync, :any, required: true

  attr :return_focus, :string,
    default: nil,
    doc: "id of the element to focus when the comparison goes; a dialog restores focus itself"

  def review(assigns) do
    ~H"""
    <div
      id="license-sync-result"
      phx-hook=".ReturnFocus"
      data-return-focus={@return_focus}
      aria-live="polite"
      class="mt-2 text-sm"
    >
      <.state :if={@sync} sync={@sync} />
    </div>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".ReturnFocus">
      // Accepting or cancelling removes the button that had the keyboard
      // focus. A submit disables it first, which already drops the focus, so
      // the button is remembered from when it was focused.
      export default {
        mounted() {
          this.el.addEventListener("focusin", (e) => { this.focused = e.target })
        },
        updated() {
          if (!this.focused || this.focused.isConnected) return
          this.focused = null
          const target = document.getElementById(this.el.dataset.returnFocus)
          if (target && document.activeElement === document.body) target.focus()
        }
      }
    </script>
    """
  end

  attr :sync, :any, required: true

  defp state(%{sync: {:loading, _member_id}} = assigns) do
    ~H"""
    <p id="license-sync-message">Checking license records…</p>
    """
  end

  defp state(%{sync: {:error, message}} = assigns) do
    assigns = assign(assigns, message: message)

    ~H"""
    <p id="license-sync-message">{@message}</p>
    """
  end

  defp state(%{sync: {:review, proposal, chosen, message}} = assigns) do
    assigns =
      assign(assigns,
        proposal: proposal,
        license: proposal.license,
        chosen: chosen,
        message: message
      )

    ~H"""
    <div id="license-sync-review" class="rounded-box border border-base-300 p-3">
      <p class="font-semibold">
        <span class="font-mono">{@proposal.call_sign}</span> · {@license.name || "No name listed"}
      </p>
      <p :if={@license.expires_on}>Expires: {@license.expires_on}</p>
      <p :if={License.expired?(@license)} id="license-expired" class="text-warning font-semibold">
        This license has expired. Operating isn't allowed until it is renewed.
      </p>
      <p :if={@license.source == :hamdb} class="text-base-content/60">
        From HamDB, which can be behind the FCC.
      </p>
      <p :if={@license.kind == :club} id="license-club" class="mt-2">
        This isn't a person's license, so there is nothing to sync.
      </p>
      <p
        :if={@license.kind == :person and @proposal.changes == []}
        id="license-up-to-date"
        class="mt-2"
      >
        The profile already matches the license.
      </p>
      <form
        :if={@proposal.changes != []}
        id="license-sync-form"
        phx-change="choose_license_changes"
        phx-submit="accept_license_changes"
        class="mt-3"
      >
        <fieldset>
          <legend class="font-semibold">Proposed changes</legend>
          <label
            :for={change <- @proposal.changes}
            for={"license-change-#{change.field}"}
            class="flex cursor-pointer items-start gap-3 py-2"
          >
            <input
              id={"license-change-#{change.field}"}
              type="checkbox"
              name="fields[]"
              value={change.field}
              checked={change.field in @chosen}
              class="checkbox checkbox-sm mt-0.5"
            />
            <span class="min-w-0 break-words">
              <span class="block font-medium">{label(change.field)}</span>
              <span class="block text-base-content/60">Now: {value(change.from)}</span>
              <span class="block">Proposed: {value(change.to)}</span>
              <span :if={change.field == :qth_point} class="block text-base-content/60">
                Only estimated from the mailing address. Saving it shows it to approved members.
              </span>
            </span>
          </label>
        </fieldset>
        <p :if={@message} id="license-sync-error" class="text-error">{@message}</p>
        <div class="mt-2 flex gap-2">
          <.button class="btn btn-primary btn-sm">Accept selected changes</.button>
          <button type="button" phx-click="cancel_license_sync" class="btn btn-ghost btn-sm">
            Cancel
          </button>
        </div>
      </form>
    </div>
    """
  end

  defp label(:name), do: "Name"
  defp label(:license_class), do: "License class"
  defp label(:qth_address), do: "QTH address"
  defp label(:qth_point), do: "QTH location"

  defp value(blank) when blank in [nil, ""], do: "Not set"
  defp value(class) when is_atom(class), do: Member.license_class_label(class)

  defp value(%Geo.Point{} = point),
    do: "#{degrees(MapHelpers.lat(point))}, #{degrees(MapHelpers.lng(point))}"

  defp value(text), do: text

  defp degrees(number), do: :erlang.float_to_binary(number / 1, decimals: 4)
end
