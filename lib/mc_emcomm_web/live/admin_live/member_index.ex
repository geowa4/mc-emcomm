defmodule McEmcommWeb.AdminLive.MemberIndex do
  @moduledoc "Membership approvals, position editing, and the membership_audit trail (§9.6)."

  use McEmcommWeb, :live_view

  alias McEmcomm.Members
  alias McEmcommWeb.LicenseSyncComponents
  alias McEmcommWeb.ParamHelpers
  alias McEmcommWeb.UserAuth

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(
       page_title: "Members",
       positions: Members.list_positions(),
       reason_for: nil,
       audit_for: nil,
       invite_form: nil,
       sync_for: nil,
       sync: nil,
       correct_for: nil,
       correct_form: nil
     )
     |> load_members()}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active_net={@active_net}>
      <.header>
        Members
        <:actions>
          <.button id="invite-member" phx-click="new_invite" class="btn btn-primary">
            Invite member
          </.button>
        </:actions>
      </.header>

      <.modal :if={@invite_form} id="invite-modal" title="Invite member" on_close="cancel_invite">
        <.form for={@invite_form} id="invite-form" phx-change="validate_invite" phx-submit="invite">
          <.input
            field={@invite_form[:email]}
            type="email"
            label="Email"
            autocomplete="off"
            spellcheck="false"
            required
          />
          <.input field={@invite_form[:name]} type="text" label="Full name" required />
          <.input
            field={@invite_form[:call_sign]}
            type="text"
            label="Call sign (optional)"
            autocomplete="off"
          />
          <p class="text-sm text-base-content/60">
            The member is <strong>approved</strong>
            right away and is emailed instructions for logging in. Someone who already
            registered and is pending is approved as they registered.
          </p>
          <div class="modal-action">
            <button type="button" phx-click="cancel_invite" class="btn btn-ghost">Cancel</button>
            <.button phx-disable-with="Inviting..." class="btn btn-primary">Send invitation</.button>
          </div>
        </.form>
      </.modal>

      <section id="pending-members-section" class="mb-10">
        <h2 class="flex items-center gap-2 text-lg font-semibold">
          Pending approval
          <span :if={@pending_members != []} class="badge badge-warning badge-sm">
            {length(@pending_members)}
          </span>
        </h2>
        <p
          :if={@pending_members == []}
          id="pending-members-empty"
          class="text-sm text-base-content/60"
        >
          No members are waiting for approval.
        </p>
        <.table
          :if={@pending_members != []}
          id="pending-members"
          rows={@pending_members}
          row_id={&"pending-members-#{&1.id}"}
        >
          <:col :let={m} label="Name">{m.name}</:col>
          <:col :let={m} label="Call sign">{m.call_sign}</:col>
          <:col :let={m} label="Registered">{Calendar.strftime(m.inserted_at, "%Y-%m-%d")}</:col>
          <:action :let={m}>
            <button type="button" class="link link-hover" phx-click="approve" phx-value-id={m.id}>Approve<span class="sr-only">{m.name}</span></button>
          </:action>
          <:action :let={m}>
            <button
              type="button"
              class="link link-hover"
              phx-click="show_reason"
              phx-value-id={m.id}
              phx-value-to="rejected"
            >Reject<span class="sr-only">{m.name}</span></button>
          </:action>
          <:action :let={m}>
            <button
              id={"correct-account-#{m.id}"}
              type="button"
              class="link link-hover"
              phx-click="correct_account"
              phx-value-id={m.id}
            >Edit email or call sign<span class="sr-only">{m.name}</span></button>
          </:action>
          <:action :let={m}>
            <button type="button" class="link link-hover" phx-click="show_audit" phx-value-id={m.id}>Audit<span class="sr-only">{m.name}</span></button>
          </:action>
        </.table>
      </section>

      <h2 class="text-lg font-semibold">All members</h2>
      <.table id="members" rows={@members} row_id={&"members-#{&1.id}"}>
        <:col :let={m} label="Name">{m.name}</:col>
        <:col :let={m} label="Call sign">{m.call_sign}</:col>
        <:col :let={m} label="Status"><span class="badge badge-sm">{m.status}</span></:col>
        <:col :let={m} label="Emergency contact">
          <span :if={m.emergency_contact_name} id={"emergency-contact-#{m.id}"} class="text-sm">
            {m.emergency_contact_name}
            <span :if={m.emergency_contact_relation}>({m.emergency_contact_relation})</span>
            <br />
            <a href={"tel:#{m.emergency_contact_phone}"} class="link link-hover">
              {m.emergency_contact_phone}
            </a>
          </span>
        </:col>
        <:col :let={m} label="Positions">
          <form id={"positions-form-#{m.id}"} phx-change="update_positions" phx-value-id={m.id}>
            <input type="hidden" name="position_ids[]" value="" />
            <button
              type="button"
              class="btn btn-sm btn-outline max-w-56 justify-between gap-2 font-normal"
              popovertarget={"positions-popover-#{m.id}"}
              style={"anchor-name:--positions-anchor-#{m.id}"}
              aria-label={"Positions held by #{m.name}: #{position_summary(m)}"}
            >
              <span class="truncate">{position_summary(m)}</span>
              <.icon name="hero-chevron-down" class="size-4 shrink-0" />
            </button>
            <fieldset
              id={"positions-popover-#{m.id}"}
              popover
              class="dropdown w-64 rounded-box border border-base-300 bg-base-100 p-2 shadow-md"
              style={"position-anchor:--positions-anchor-#{m.id}"}
            >
              <legend class="sr-only">Positions held by {m.name}</legend>
              <label
                :for={position <- @positions}
                class="label flex cursor-pointer justify-start gap-2 py-1 text-sm"
              >
                <input
                  type="checkbox"
                  name="position_ids[]"
                  value={position.id}
                  checked={position.id in Enum.map(m.positions, & &1.id)}
                  disabled={
                    m.status != :approved and position.id not in Enum.map(m.positions, & &1.id)
                  }
                  class="checkbox checkbox-xs"
                />
                {position.name}
              </label>
            </fieldset>
          </form>
        </:col>
        <:action :let={m}>
          <button
            :if={m.status == :approved}
            type="button"
            class="link link-hover"
            phx-click="show_reason"
            phx-value-id={m.id}
            phx-value-to="inactive"
          >
            Deactivate<span class="sr-only">{m.name}</span>
          </button>
          <button
            :if={m.status == :inactive and is_nil(m.user.deactivated_at)}
            type="button"
            class="link link-hover"
            phx-click="approve"
            phx-value-id={m.id}
          >Reactivate<span class="sr-only">{m.name}</span></button>
          <button
            :if={m.status == :rejected}
            type="button"
            class="link link-hover"
            phx-click="reopen"
            phx-value-id={m.id}
          >Reopen<span class="sr-only">{m.name}</span></button>
        </:action>
        <:action :let={m}>
          <button
            :if={m.status == :approved}
            id={"sync-license-#{m.id}"}
            type="button"
            class="link link-hover"
            phx-click="sync_license"
            phx-value-id={m.id}
          >Sync license<span class="sr-only">{m.name}</span></button>
        </:action>
        <:action :let={m}>
          <button
            :if={Members.account_correctable?(m)}
            id={"correct-account-#{m.id}"}
            type="button"
            class="link link-hover"
            phx-click="correct_account"
            phx-value-id={m.id}
          >Edit email or call sign<span class="sr-only">{m.name}</span></button>
        </:action>
        <:action :let={m}>
          <button type="button" class="link link-hover" phx-click="show_audit" phx-value-id={m.id}>Audit<span class="sr-only">{m.name}</span></button>
        </:action>
      </.table>

      <.modal
        :if={@reason_for}
        id="reason-modal"
        title={if @reason_for.to == "inactive", do: "Deactivate member", else: "Reject member"}
        on_close="cancel_reason"
      >
        <.form
          for={to_form(%{"reason" => ""}, as: "transition")}
          id="reason-form"
          phx-submit="do_transition"
        >
          <input type="hidden" name="transition[id]" value={@reason_for.id} />
          <input type="hidden" name="transition[to]" value={@reason_for.to} />
          <.input
            name="transition[reason]"
            value=""
            label={"Reason for #{@reason_for.to}"}
            required
          />
          <div class="modal-action">
            <button type="button" phx-click="cancel_reason" class="btn btn-ghost">Cancel</button>
            <.button class="btn btn-primary">Confirm</.button>
          </div>
        </.form>
      </.modal>

      <.modal
        :if={@correct_for}
        id="correct-account-modal"
        title={"Edit #{@correct_for.name}'s account"}
        on_close="cancel_correction"
      >
        <.form
          for={@correct_form}
          id="correct-account-form"
          phx-change="validate_correction"
          phx-submit="save_correction"
        >
          <.input
            field={@correct_form[:email]}
            type="email"
            label="Email"
            autocomplete="off"
            spellcheck="false"
            required
          />
          <.input
            field={@correct_form[:call_sign]}
            type="text"
            label="Call sign (optional)"
            autocomplete="off"
          />
          <p class="text-sm text-base-content/60">
            A new email address removes the account's password and logs it out everywhere. The
            member confirms the address by requesting a login link.
            <span :if={@correct_for.status == :approved}>They are emailed how to do that.</span>
            <span :if={@correct_for.status != :approved}>
              They are not emailed until they are approved.
            </span>
          </p>
          <div class="modal-action">
            <button type="button" phx-click="cancel_correction" class="btn btn-ghost">Cancel</button>
            <.button phx-disable-with="Saving..." class="btn btn-primary">Save</.button>
          </div>
        </.form>
      </.modal>

      <.modal
        :if={@sync_for}
        id="license-sync-modal"
        title={"Sync #{@sync_for.name} from license"}
        on_close="cancel_license_sync"
      >
        <p class="text-sm text-base-content/60">
          Compares the saved profile with the member's license record. Nothing changes until you
          accept it.
        </p>
        <LicenseSyncComponents.review sync={@sync} />
        <div :if={!LicenseSyncComponents.changes?(@sync)} class="modal-action">
          <button type="button" phx-click="cancel_license_sync" class="btn btn-ghost">Close</button>
        </div>
      </.modal>

      <.modal
        :if={@audit_for}
        id="audit-modal"
        title={"Audit trail — #{@audit_for.call_sign || @audit_for.name}"}
        on_close="close_audit"
      >
        <ul class="list bg-base-100 rounded-box border border-base-300">
          <li :for={a <- Members.list_audit_for_member(@audit_for.id)} class="list-row">
            {a.from_status} <span class="sr-only">to</span><span aria-hidden="true">&rarr;</span>
            {a.to_status} &middot; {a.inserted_at}
            <span :if={a.reason}> &mdash; {a.reason}</span>
          </li>
        </ul>
        <div class="modal-action">
          <button type="button" phx-click="close_audit" class="btn btn-ghost">Close</button>
        </div>
      </.modal>
    </Layouts.app>
    """
  end

  @impl true
  def handle_event("new_invite", _params, socket) do
    {:noreply, assign_invite_form(socket, Members.change_invitation())}
  end

  def handle_event("cancel_invite", _params, socket),
    do: {:noreply, assign(socket, invite_form: nil)}

  def handle_event("validate_invite", %{"invitation" => params}, socket) do
    changeset = params |> Members.change_invitation() |> Map.put(:action, :validate)
    {:noreply, assign_invite_form(socket, changeset)}
  end

  def handle_event("invite", %{"invitation" => params}, socket) do
    case Members.invite_member(params, socket.assigns.current_scope.user) do
      {:ok, member} ->
        {:noreply,
         socket
         |> assign(invite_form: nil)
         |> put_flash(:info, "#{member.name} is approved and has been emailed.")
         |> load_members()}

      {:error, changeset} ->
        {:noreply, assign_invite_form(socket, changeset)}
    end
  end

  def handle_event("approve", %{"id" => id}, socket) do
    transition(socket, Members.get_member!(id), :approved, nil)
  end

  def handle_event("reopen", %{"id" => id}, socket) do
    transition(socket, Members.get_member!(id), :pending, nil)
  end

  def handle_event("show_reason", %{"id" => id, "to" => to}, socket) do
    {:noreply, assign(socket, reason_for: %{id: id, to: to})}
  end

  def handle_event("cancel_reason", _params, socket),
    do: {:noreply, assign(socket, reason_for: nil)}

  def handle_event(
        "do_transition",
        %{"transition" => %{"id" => id, "to" => to, "reason" => reason}},
        socket
      ) do
    socket = assign(socket, reason_for: nil)
    # `to` stays a string: Members.transition_status/4 validates it against the
    # legal transitions before it ever becomes an atom.
    transition(socket, Members.get_member!(id), to, reason)
  end

  def handle_event("correct_account", %{"id" => id}, socket) do
    member = Members.get_member_with_user!(id)

    {:noreply,
     socket
     |> assign(correct_for: member)
     |> assign_correct_form(Members.change_account_correction(member))}
  end

  def handle_event("cancel_correction", _params, socket), do: {:noreply, close_correction(socket)}

  def handle_event("validate_correction", %{"correction" => params}, socket) do
    changeset = Members.change_account_correction(socket.assigns.correct_for, params)
    {:noreply, assign_correct_form(socket, Map.put(changeset, :action, :validate))}
  end

  def handle_event("save_correction", %{"correction" => params}, socket) do
    case Members.correct_account(
           socket.assigns.correct_for,
           params,
           socket.assigns.current_scope.user
         ) do
      {:ok, %{member: member, expired_tokens: expired_tokens}} ->
        UserAuth.disconnect_sessions(expired_tokens)

        {:noreply,
         socket
         |> close_correction()
         |> put_flash(:info, "#{member.name}'s account was updated.")
         |> load_members()}

      {:error, :not_correctable} ->
        # The list is out of date: they were approved or confirmed meanwhile.
        {:noreply,
         socket
         |> close_correction()
         |> put_flash(:error, "That account can no longer be edited here.")
         |> load_members()}

      {:error, changeset} ->
        {:noreply, assign_correct_form(socket, changeset)}
    end
  end

  # `LicenseSync` itself refuses anyone who is not approved.
  def handle_event("sync_license", %{"id" => id}, socket) do
    member = Members.get_member!(id)
    {:noreply, socket |> assign(sync_for: member) |> LicenseSyncComponents.start(member.id)}
  end

  def handle_event("choose_license_changes", params, socket),
    do: {:noreply, LicenseSyncComponents.choose(socket, params)}

  def handle_event("cancel_license_sync", _params, socket),
    do: {:noreply, assign(socket, sync_for: nil, sync: nil)}

  def handle_event("accept_license_changes", params, socket) do
    case LicenseSyncComponents.accept(socket, params) do
      {:ok, member, _accepted, socket} ->
        {:noreply,
         socket
         |> assign(sync_for: nil)
         |> put_flash(:info, "#{member.name}'s profile was updated from their license.")
         |> load_members()}

      {:error, socket} ->
        {:noreply, socket}
    end
  end

  def handle_event("show_audit", %{"id" => id}, socket) do
    {:noreply, assign(socket, audit_for: Members.get_member!(id))}
  end

  def handle_event("close_audit", _params, socket),
    do: {:noreply, assign(socket, audit_for: nil)}

  def handle_event("update_positions", %{"id" => id} = params, socket) do
    position_ids =
      params
      |> Map.get("position_ids", [])
      |> Enum.map(&ParamHelpers.id/1)
      |> Enum.reject(&is_nil/1)

    member = Members.get_member!(id)

    case Members.update_member_positions(member, position_ids) do
      {:ok, _} ->
        {:noreply, load_members(socket)}

      {:error, :not_approved} ->
        {:noreply,
         socket
         |> put_flash(:error, "Only approved members can hold positions.")
         |> load_members()}
    end
  end

  @impl true
  def handle_async(:license_sync, result, socket),
    do: {:noreply, LicenseSyncComponents.finish(socket, result)}

  defp assign_invite_form(socket, changeset) do
    assign(socket, invite_form: to_form(changeset, as: "invitation"))
  end

  defp assign_correct_form(socket, changeset) do
    assign(socket, correct_form: to_form(changeset, as: "correction"))
  end

  defp close_correction(socket), do: assign(socket, correct_for: nil, correct_form: nil)

  defp load_members(socket) do
    {pending, others} = Enum.split_with(Members.list_members(), &(&1.status == :pending))
    assign(socket, pending_members: pending, members: others)
  end

  defp position_summary(%{positions: []}), do: "None"
  defp position_summary(%{positions: positions}), do: Enum.map_join(positions, ", ", & &1.name)

  defp transition(socket, member, to_status, reason) do
    actor = socket.assigns.current_scope.user

    case Members.transition_status(member, to_status, actor, reason) do
      {:ok, _} ->
        {:noreply, load_members(socket)}

      {:error, :illegal_transition} ->
        # Most likely the list is out of date: somebody else got there first.
        {:noreply,
         socket |> put_flash(:error, "That status change isn't allowed.") |> load_members()}

      {:error, changeset} ->
        {:noreply, put_flash(socket, :error, "Error: #{inspect(changeset.errors)}")}
    end
  end
end
