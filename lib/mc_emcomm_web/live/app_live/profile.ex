defmodule McEmcommWeb.AppLive.Profile do
  use McEmcommWeb, :live_view

  alias McEmcomm.Accounts.Scope
  alias McEmcomm.Callsigns
  alias McEmcomm.Capabilities
  alias McEmcomm.Certifications
  alias McEmcomm.Courses
  alias McEmcomm.Members
  alias McEmcomm.Members.Member
  alias McEmcomm.Storage
  alias McEmcommWeb.LicenseSyncComponents
  alias McEmcommWeb.MapHelpers
  alias McEmcommWeb.ParamHelpers

  @impl true
  def mount(_params, _session, socket) do
    member = socket.assigns.current_scope.member

    socket =
      if member do
        assign_profile(socket, member)
      else
        socket
        |> put_flash(:error, "Your account has no member profile.")
        |> push_navigate(to: ~p"/app")
      end

    # Each course/certification row gets its own upload config (named by
    # record id) rather than one shared name reused across every
    # <.live_file_input> — a single config rendered in multiple rows would
    # have them all mirror the same pending entry.
    socket =
      Enum.reduce(socket.assigns[:courses] || [], socket, fn course, socket ->
        allow_upload(socket, course_upload_name(course.id),
          accept: :any,
          max_entries: 1,
          external: &presign_entry/2
        )
      end)

    socket =
      Enum.reduce(socket.assigns[:certifications] || [], socket, fn cert, socket ->
        socket
        |> allow_upload(task_book_upload_name(cert.id),
          accept: :any,
          max_entries: 1,
          external: &presign_entry/2
        )
        |> allow_upload(certificate_upload_name(cert.id),
          accept: :any,
          max_entries: 1,
          external: &presign_entry/2
        )
      end)

    {:ok, socket}
  end

  defp course_upload_name(course_id), do: :"course_evidence_#{course_id}"
  defp task_book_upload_name(cert_id), do: :"task_book_#{cert_id}"
  defp certificate_upload_name(cert_id), do: :"certificate_#{cert_id}"

  defp assign_profile(socket, member) do
    assign(socket,
      page_title: "My Profile",
      member: member,
      form: to_form(Members.change_profile(member)),
      capabilities: Capabilities.list_capabilities(active_only: true),
      member_capabilities: Capabilities.list_member_capabilities(member.id),
      courses: Courses.list_courses(active_only: true),
      member_courses: Courses.list_member_courses(member.id),
      certifications: Certifications.list_certifications(active_only: true),
      member_certifications: Certifications.list_member_certifications(member.id),
      # Dates typed into a course or certification row but not yet saved, keyed
      # by record id. The rows bind `phx-change` so the client tracks chosen
      # files, and every change re-renders the row: an unfocused input takes
      # the server's value on patch, so the typed date has to live here or it
      # would be wiped the moment the member picks a file.
      course_drafts: %{},
      certification_drafts: %{},
      # Courses whose form was reopened with Update. A course with evidence on
      # file shows a link to it in place of the form.
      editing_courses: MapSet.new(),
      # See `McEmcommWeb.LicenseSyncComponents`.
      sync: nil,
      tile_url: MapHelpers.tile_url()
    )
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active_net={@active_net}>
      <.header>My Profile</.header>

      <p
        :if={Scope.pending_member?(@current_scope)}
        id="profile-pending"
        class="alert alert-info mb-4"
      >
        Your membership is waiting for approval. You can fill in your profile now; the rest of the
        member portal opens once an administrator approves you.
      </p>

      <%!-- §34: a pending member must not be given the licensee's address. --%>
      <section
        :if={Scope.approved_member?(@current_scope)}
        id="license-sync"
        class="max-w-lg mb-8"
        aria-labelledby="license-sync-heading"
      >
        <h2 id="license-sync-heading" class="text-lg font-semibold">Sync from license</h2>
        <p id="license-sync-help" class="text-sm text-base-content/60 mb-2">
          Compares your saved profile with your license record. Only your call sign is sent, to
          callook.info or HamDB, and nothing changes until you accept it.
        </p>
        <button
          id="license-sync-button"
          type="button"
          phx-click="sync_license"
          class="btn btn-secondary btn-sm"
          aria-describedby="license-sync-help"
        >
          Sync from license
        </button>
        <LicenseSyncComponents.review sync={@sync} return_focus="license-sync-button" />
      </section>

      <.form for={@form} id="profile-form" phx-change="validate" phx-submit="save" class="max-w-lg">
        <.input field={@form[:name]} label="Full name" required />
        <.input field={@form[:call_sign]} label="Call sign" />
        <.input
          field={@form[:license_class]}
          type="select"
          label="License class"
          prompt="Select one"
          options={Enum.map(Member.license_classes(), &{Member.license_class_label(&1), &1})}
        />
        <.input field={@form[:qth_address]} label="QTH address" />
      </.form>

      <section id="qth-location" class="max-w-lg" aria-labelledby="qth-location-heading">
        <h2 id="qth-location-heading" class="text-lg font-semibold mt-8">QTH location</h2>
        <.map_picker
          id="qth-map"
          label="QTH location map"
          point={@member.qth_point}
          tile_url={@tile_url}
          on_submit="set_qth_point"
          instructions="Click the map to drop a pin, or enter the coordinates below. Either saves right away."
        />
      </section>

      <%!-- Part of #profile-form through the `form` attribute: the map's
            coordinate form sits between them, and forms cannot nest. --%>
      <div class="max-w-lg">
        <fieldset id="emergency-contact" class="mt-8">
          <legend class="text-lg font-semibold">Emergency contact</legend>
          <p class="text-sm text-base-content/60">
            Optional. Who should we reach if something happens to you during a deployment?
          </p>
          <.input form="profile-form" field={@form[:emergency_contact_name]} label="Contact name" />
          <.input
            form="profile-form"
            field={@form[:emergency_contact_phone]}
            type="tel"
            label="Contact phone"
          />
          <.input
            form="profile-form"
            field={@form[:emergency_contact_relation]}
            label="Relation to you"
            placeholder="Spouse, parent, neighbor…"
          />
        </fieldset>

        <.button form="profile-form" phx-disable-with="Saving..." class="btn btn-primary mt-4">
          Save profile
        </.button>
      </div>

      <section id="capabilities-section" aria-labelledby="capabilities-heading">
        <h2 id="capabilities-heading" class="text-lg font-semibold mt-8">Capabilities</h2>
        <p id="capabilities-help" class="text-sm text-base-content/60 mb-2">
          Switch on what you can bring to a deployment. Changes save immediately.
        </p>
        <ul
          id="capabilities"
          class="list bg-base-100 rounded-box border border-base-300"
          aria-describedby="capabilities-help"
        >
          <.catalog_empty
            id="capabilities-empty"
            records={@capabilities}
            noun="capabilities"
            admin_path={~p"/admin/capabilities"}
            current_scope={@current_scope}
          />
          <li
            :for={cap <- @capabilities}
            class={["list-row", capability_claimed?(@member_capabilities, cap.id) && "bg-success/10"]}
          >
            <label
              for={"capability-#{cap.id}"}
              class="list-col-grow flex items-center gap-4 cursor-pointer"
            >
              <span class="flex-1 min-w-0">
                <span id={"capability-name-#{cap.id}"} class="block font-medium">{cap.name}</span>
                <span
                  :if={cap.description}
                  id={"capability-description-#{cap.id}"}
                  class="block text-sm text-base-content/60"
                >
                  {cap.description}
                </span>
              </span>
              <input
                id={"capability-#{cap.id}"}
                type="checkbox"
                role="switch"
                class="toggle toggle-success"
                checked={capability_claimed?(@member_capabilities, cap.id)}
                aria-labelledby={"capability-name-#{cap.id}"}
                aria-describedby={cap.description && "capability-description-#{cap.id}"}
                phx-click="toggle_capability"
                phx-value-id={cap.id}
              />
            </label>
          </li>
        </ul>
      </section>

      <section id="courses-section" aria-labelledby="courses-heading">
        <h2 id="courses-heading" class="text-lg font-semibold mt-8">Courses</h2>
        <ul id="courses" class="list bg-base-100 rounded-box border border-base-300">
          <.catalog_empty
            id="courses-empty"
            records={@courses}
            noun="courses"
            admin_path={~p"/admin/courses"}
            current_scope={@current_scope}
          />
          <li :for={course <- @courses} class="list-row">
            <div class="list-col-grow min-w-0 flex flex-col gap-3">
              <div class="flex items-center gap-2">
                <span class="font-medium">{course.name}</span>
                <.button
                  :if={!course_form_open?(@member_courses, @editing_courses, course.id)}
                  id={"course-update-#{course.id}"}
                  phx-click="edit_course"
                  phx-value-course_id={course.id}
                  class="btn btn-sm btn-secondary ml-auto"
                >
                  Update<span class="sr-only">{course.name}</span>
                </.button>
              </div>
              <div
                :if={mc = recorded_course(@member_courses, course.id)}
                id={"course-record-#{course.id}"}
                class="flex items-center gap-2"
              >
                <span :if={mc.completed_on} class="badge badge-sm badge-success shrink-0">
                  Completed {mc.completed_on}
                </span>
                <span :if={mc.verified} class="badge badge-sm badge-info shrink-0">Verified</span>
                <button
                  :if={mc.evidence_key}
                  type="button"
                  id={"course-evidence-#{course.id}"}
                  phx-click="view_course_evidence"
                  phx-value-course_id={course.id}
                  title={mc.evidence_filename}
                  class="link text-sm truncate min-w-0"
                >
                  <span class="sr-only">{course.name} evidence:</span>
                  {mc.evidence_filename || "View evidence"}
                </button>
              </div>
              <form
                :if={course_form_open?(@member_courses, @editing_courses, course.id)}
                id={"course-form-#{course.id}"}
                phx-change="validate_course"
                phx-submit="save_course"
                phx-value-course_id={course.id}
                class="grid grid-cols-1 gap-x-4 gap-y-2 items-end sm:grid-cols-[12rem_1fr_auto]"
                aria-label={"#{course.name} completion"}
              >
                <div class="fieldset">
                  <label for={"course-completed-on-#{course.id}"} class="label">Completed on</label>
                  <input
                    type="date"
                    id={"course-completed-on-#{course.id}"}
                    name="completed_on"
                    value={
                      Map.get(@course_drafts, course.id, completed_on(@member_courses, course.id))
                    }
                    phx-mounted={MapSet.member?(@editing_courses, course.id) && JS.focus()}
                    class="input w-full"
                  />
                </div>
                <div class="fieldset">
                  <.upload_field upload={@uploads[course_upload_name(course.id)]} label="Evidence" />
                </div>
                <div class="flex gap-2 mb-1">
                  <.button class="btn btn-secondary">
                    Save<span class="sr-only">{course.name}</span>
                  </.button>
                  <button
                    :if={MapSet.member?(@editing_courses, course.id)}
                    type="button"
                    id={"course-cancel-#{course.id}"}
                    phx-click="cancel_course_edit"
                    phx-value-course_id={course.id}
                    class="btn btn-ghost"
                  >
                    Cancel<span class="sr-only">updating {course.name}</span>
                  </button>
                </div>
              </form>
            </div>
          </li>
        </ul>
      </section>

      <section id="certifications-section" aria-labelledby="certifications-heading">
        <h2 id="certifications-heading" class="text-lg font-semibold mt-8">Certifications</h2>
        <ul id="certifications" class="list bg-base-100 rounded-box border border-base-300">
          <.catalog_empty
            id="certifications-empty"
            records={@certifications}
            noun="certifications"
            admin_path={~p"/admin/certifications"}
            current_scope={@current_scope}
          />
          <li :for={cert <- @certifications} class="list-row">
            <div class="list-col-grow flex flex-col gap-3">
              <div class="flex flex-wrap items-center gap-2">
                <span class="font-medium">{cert.name}</span>
                <span :if={cert.prerequisite_course} class="contents">
                  <span class="text-sm text-base-content/60">
                    Prerequisite: {cert.prerequisite_course.name}
                  </span>
                  <span
                    :if={prerequisite_met?(@member_courses, cert)}
                    class="badge badge-sm badge-success"
                  >met</span>
                  <span
                    :if={!prerequisite_met?(@member_courses, cert)}
                    class="badge badge-sm badge-warning"
                  >not yet</span>
                </span>
                <span
                  :if={mc = member_certification(@member_certifications, cert.id)}
                  class="contents"
                >
                  <span :if={mc.verified} class="badge badge-sm badge-info">Verified</span>
                </span>
              </div>
              <form
                id={"certification-form-#{cert.id}"}
                phx-change="validate_certification"
                phx-submit="save_certification"
                phx-value-certification_id={cert.id}
                class="grid grid-cols-1 gap-x-4 gap-y-2 items-end sm:grid-cols-2 lg:grid-cols-[12rem_1fr_1fr_auto]"
                aria-label={"#{cert.name} certification"}
              >
                <div class="fieldset">
                  <label for={"certification-issued-on-#{cert.id}"} class="label">Issued on</label>
                  <input
                    type="date"
                    id={"certification-issued-on-#{cert.id}"}
                    name="issued_on"
                    value={
                      Map.get(
                        @certification_drafts,
                        cert.id,
                        cert_field(@member_certifications, cert.id, :issued_on)
                      )
                    }
                    class="input w-full"
                  />
                </div>
                <div class="fieldset">
                  <.upload_field upload={@uploads[task_book_upload_name(cert.id)]} label="Task book" />
                </div>
                <div class="fieldset">
                  <.upload_field
                    upload={@uploads[certificate_upload_name(cert.id)]}
                    label="Certificate"
                  />
                </div>
                <.button class="btn btn-secondary mb-1">
                  Save<span class="sr-only">{cert.name}</span>
                </.button>
              </form>
            </div>
          </li>
        </ul>
      </section>
    </Layouts.app>
    """
  end

  attr :id, :string, required: true
  attr :records, :list, required: true
  attr :noun, :string, required: true
  attr :admin_path, :string, required: true
  attr :current_scope, Scope, required: true

  # What a member sees in a section whose catalog is empty. Until leadership
  # publishes something there is nothing to claim, and a bare box reads as
  # broken; an admin is pointed at the page that fills it.
  defp catalog_empty(assigns) do
    ~H"""
    <li :if={@records == []} id={@id} class="list-row text-sm text-base-content/60">
      <span class="list-col-grow">
        <%= if Scope.admin?(@current_scope) do %>
          No {@noun} are in the catalog yet.
          <.link navigate={@admin_path} class="link">Add {@noun}</.link>
          so members can record them here.
        <% else %>
          No {@noun} have been set up yet. Once an administrator adds some, this is where
          you'll record yours.
        <% end %>
      </span>
    </li>
    """
  end

  # "Completed on must be in the past. Evidence is required."
  defp changeset_error_message(changeset) do
    changeset
    |> Ecto.Changeset.traverse_errors(&translate_error/1)
    |> Enum.map_join(" ", fn {field, messages} ->
      "#{Phoenix.Naming.humanize(field)} #{Enum.join(messages, " and ")}."
    end)
  end

  defp capability_claimed?(member_capabilities, capability_id),
    do: Enum.any?(member_capabilities, &(&1.capability_id == capability_id))

  defp member_course(member_courses, course_id),
    do: Enum.find(member_courses, &(&1.course_id == course_id))

  # The member's record, when it holds anything to show beneath the course name.
  defp recorded_course(member_courses, course_id) do
    mc = member_course(member_courses, course_id)
    if mc && (mc.completed_on || mc.verified || mc.evidence_key), do: mc
  end

  defp course_form_open?(member_courses, editing_courses, course_id) do
    MapSet.member?(editing_courses, course_id) or
      not match?(
        %{evidence_key: key} when is_binary(key),
        member_course(member_courses, course_id)
      )
  end

  defp completed_on(member_courses, course_id),
    do:
      member_course(member_courses, course_id) &&
        member_course(member_courses, course_id).completed_on

  defp prerequisite_met?(_member_courses, %{prerequisite_course_id: nil}), do: true

  defp prerequisite_met?(member_courses, %{prerequisite_course_id: course_id}) do
    Enum.any?(member_courses, &(&1.course_id == course_id and not is_nil(&1.completed_on)))
  end

  defp member_certification(member_certifications, cert_id),
    do: Enum.find(member_certifications, &(&1.certification_id == cert_id))

  defp cert_field(member_certifications, cert_id, field) do
    case member_certification(member_certifications, cert_id) do
      nil -> nil
      mc -> Map.get(mc, field)
    end
  end

  @impl true
  def handle_event("validate", %{"member" => params}, socket) do
    form =
      socket.assigns.member
      |> Members.change_profile(params)
      |> Map.put(:action, :validate)
      |> to_form()

    {:noreply, assign(socket, form: form)}
  end

  def handle_event("sync_license", _params, socket) do
    if call_sign_unsaved?(socket) do
      {:noreply, assign(socket, sync: {:error, "Save your new call sign first, then sync."})}
    else
      {:noreply, LicenseSyncComponents.start(socket, socket.assigns.member.id)}
    end
  end

  def handle_event("choose_license_changes", params, socket),
    do: {:noreply, LicenseSyncComponents.choose(socket, params)}

  def handle_event("cancel_license_sync", _params, socket),
    do: {:noreply, assign(socket, sync: nil)}

  def handle_event("accept_license_changes", params, socket) do
    case LicenseSyncComponents.accept(socket, params) do
      {:ok, member, accepted, socket} ->
        # What is typed and not yet saved stays, except where it was synced.
        params = Map.drop(socket.assigns.form.params, Enum.map(accepted, &to_string/1))

        socket =
          socket
          |> assign(member: member, form: to_form(Members.change_profile(member, params)))
          |> put_flash(:info, "Profile updated from your license.")

        {:noreply,
         if(:qth_point in accepted,
           do: MapHelpers.push_point(socket, "qth-map", member.qth_point),
           else: socket
         )}

      {:error, socket} ->
        {:noreply, socket}
    end
  end

  def handle_event("point_selected", params, socket) do
    handle_event("set_qth_point", params, socket)
  end

  # The typed-coordinates alternative to clicking the map.
  def handle_event("set_qth_point", params, socket) do
    case MapHelpers.parse_coordinates(params) do
      {:ok, point} -> save_qth_point(socket, point)
      :error -> {:noreply, put_flash(socket, :error, MapHelpers.invalid_coordinates_message())}
    end
  end

  def handle_event("save", %{"member" => params}, socket) do
    case Members.update_profile(socket.assigns.member, params) do
      {:ok, member} ->
        {:noreply,
         socket
         |> put_flash(:info, "Profile updated.")
         |> assign(member: member, form: to_form(Members.change_profile(member)), sync: nil)}

      {:error, changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  def handle_event("toggle_capability", %{"id" => id}, socket) do
    case ParamHelpers.known_id(socket.assigns.capabilities, id) do
      nil -> {:noreply, socket}
      capability_id -> toggle_capability(socket, capability_id)
    end
  end

  # Fires on every change in a course row, file picks included; the typed date
  # is kept so the re-render doesn't erase it (see `course_drafts` in mount).
  def handle_event("validate_course", %{"course_id" => course_id} = params, socket) do
    case ParamHelpers.known_id(socket.assigns.courses, course_id) do
      nil ->
        {:noreply, socket}

      course_id ->
        drafts = Map.put(socket.assigns.course_drafts, course_id, params["completed_on"])
        {:noreply, assign(socket, course_drafts: drafts)}
    end
  end

  def handle_event("validate_certification", %{"certification_id" => cert_id} = params, socket) do
    case ParamHelpers.known_id(socket.assigns.certifications, cert_id) do
      nil ->
        {:noreply, socket}

      cert_id ->
        drafts = Map.put(socket.assigns.certification_drafts, cert_id, params["issued_on"])
        {:noreply, assign(socket, certification_drafts: drafts)}
    end
  end

  # The id is checked against the courses this socket rendered before it is
  # used: `course_upload_name/1` interpolates it into an atom, so an arbitrary
  # id would both create atoms without bound and raise on an unknown upload.
  def handle_event("save_course", %{"course_id" => course_id} = params, socket) do
    case ParamHelpers.known_id(socket.assigns.courses, course_id) do
      nil -> {:noreply, socket}
      course_id -> save_course(socket, course_id, params)
    end
  end

  def handle_event("edit_course", %{"course_id" => course_id}, socket) do
    case ParamHelpers.known_id(socket.assigns.courses, course_id) do
      nil -> {:noreply, socket}
      course_id -> {:noreply, update(socket, :editing_courses, &MapSet.put(&1, course_id))}
    end
  end

  def handle_event("cancel_course_edit", %{"course_id" => course_id}, socket) do
    case ParamHelpers.known_id(socket.assigns.courses, course_id) do
      nil ->
        {:noreply, socket}

      course_id ->
        {:noreply, socket |> discard_course_upload(course_id) |> close_course(course_id)}
    end
  end

  # Looked up among the member's own records, so no one else's file is reachable.
  def handle_event("view_course_evidence", %{"course_id" => course_id}, socket) do
    course_id = ParamHelpers.known_id(socket.assigns.courses, course_id)

    case member_course(socket.assigns.member_courses, course_id) do
      %{evidence_key: key} when is_binary(key) ->
        {:noreply, redirect(socket, external: Storage.presign_download_url(key))}

      _ ->
        {:noreply, put_flash(socket, :error, "That evidence is no longer available.")}
    end
  end

  def handle_event("save_certification", %{"certification_id" => cert_id} = params, socket) do
    case ParamHelpers.known_id(socket.assigns.certifications, cert_id) do
      nil -> {:noreply, socket}
      cert_id -> save_certification(socket, cert_id, params)
    end
  end

  @impl true
  def handle_async(:license_sync, result, socket),
    do: {:noreply, LicenseSyncComponents.finish(socket, result)}

  defp call_sign_unsaved?(socket) do
    typed = Phoenix.HTML.Form.input_value(socket.assigns.form, :call_sign)
    Callsigns.normalize(typed) != Callsigns.normalize(socket.assigns.member.call_sign)
  end

  defp toggle_capability(socket, capability_id) do
    member = socket.assigns.member

    capability = Enum.find(socket.assigns.capabilities, &(&1.id == capability_id))

    message =
      case Enum.find(socket.assigns.member_capabilities, &(&1.capability_id == capability_id)) do
        nil ->
          Capabilities.add_member_capability(%{
            member_id: member.id,
            capability_id: capability_id
          })

          "#{capability.name} added to your capabilities."

        mc ->
          Capabilities.remove_member_capability(mc)
          "#{capability.name} removed from your capabilities."
      end

    {:noreply,
     socket
     |> put_flash(:info, message)
     |> assign(member_capabilities: Capabilities.list_member_capabilities(member.id))}
  end

  # Drops a file chosen but not saved, so reopening the form starts clean.
  defp discard_course_upload(socket, course_id) do
    name = course_upload_name(course_id)
    Enum.reduce(socket.assigns.uploads[name].entries, socket, &cancel_upload(&2, name, &1.ref))
  end

  defp close_course(socket, course_id) do
    socket
    |> update(:editing_courses, &MapSet.delete(&1, course_id))
    |> update(:course_drafts, &Map.delete(&1, course_id))
  end

  defp save_course(socket, course_id, params) do
    member = socket.assigns.member

    evidence =
      consume_uploaded_entries(socket, course_upload_name(course_id), fn %{key: key}, entry ->
        {:ok,
         %{
           evidence_key: key,
           evidence_filename: entry.client_name,
           evidence_content_type: entry.client_type
         }}
      end)
      |> List.first() || %{}

    attrs =
      %{
        member_id: member.id,
        course_id: course_id,
        completed_on: blank_to_nil(params["completed_on"])
      }
      |> Map.merge(evidence)

    result =
      case member_course(socket.assigns.member_courses, course_id) do
        nil -> Courses.add_member_course(attrs)
        mc -> Courses.update_member_course(mc, attrs)
      end

    case result do
      {:ok, _} ->
        course = Enum.find(socket.assigns.courses, &(&1.id == course_id))

        {:noreply,
         socket
         |> put_flash(:info, "#{course.name} saved.")
         |> assign(member_courses: Courses.list_member_courses(member.id))
         |> close_course(course_id)}

      {:error, changeset} ->
        {:noreply,
         put_flash(socket, :error, "Could not save course: #{changeset_error_message(changeset)}")}
    end
  end

  defp save_certification(socket, cert_id, params) do
    member = socket.assigns.member

    task_book =
      consume_uploaded_entries(socket, task_book_upload_name(cert_id), fn %{key: key}, entry ->
        {:ok,
         %{
           task_book_key: key,
           task_book_filename: entry.client_name,
           task_book_content_type: entry.client_type
         }}
      end)
      |> List.first() || %{}

    certificate =
      consume_uploaded_entries(socket, certificate_upload_name(cert_id), fn %{key: key}, entry ->
        {:ok,
         %{
           certificate_key: key,
           certificate_filename: entry.client_name,
           certificate_content_type: entry.client_type
         }}
      end)
      |> List.first() || %{}

    attrs =
      %{
        member_id: member.id,
        certification_id: cert_id,
        issued_on: blank_to_nil(params["issued_on"])
      }
      |> Map.merge(task_book)
      |> Map.merge(certificate)

    result =
      case member_certification(socket.assigns.member_certifications, cert_id) do
        nil -> Certifications.add_member_certification(attrs)
        mc -> Certifications.update_member_certification(mc, attrs)
      end

    case result do
      {:ok, _} ->
        cert = Enum.find(socket.assigns.certifications, &(&1.id == cert_id))

        {:noreply,
         socket
         |> put_flash(:info, "#{cert.name} saved.")
         |> assign(
           member_certifications: Certifications.list_member_certifications(member.id),
           certification_drafts: Map.delete(socket.assigns.certification_drafts, cert_id)
         )}

      {:error, changeset} ->
        {:noreply,
         put_flash(
           socket,
           :error,
           "Could not save certification: #{changeset_error_message(changeset)}"
         )}
    end
  end

  defp blank_to_nil(nil), do: nil
  defp blank_to_nil(""), do: nil
  defp blank_to_nil(value), do: value

  defp presign_entry(entry, socket) do
    key = Storage.build_key("member-uploads", entry.client_name)
    presigned = Storage.presign_upload(key, entry.client_type)
    meta = %{uploader: "S3", key: key, url: presigned.url, fields: presigned.fields}
    {:ok, meta, socket}
  end

  defp save_qth_point(socket, point) do
    case Members.update_profile(socket.assigns.member, %{"qth_point" => point}) do
      {:ok, member} ->
        # What is typed or filled in but not yet saved stays in the form.
        form = to_form(Members.change_profile(member, socket.assigns.form.params))

        {:noreply,
         socket
         |> assign(member: member, form: form, sync: nil)
         |> MapHelpers.push_point("qth-map", point)}

      {:error, changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end
end
