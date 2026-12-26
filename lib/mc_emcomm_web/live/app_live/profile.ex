defmodule McEmcommWeb.AppLive.Profile do
  use McEmcommWeb, :live_view

  alias McEmcomm.Accounts.Scope
  alias McEmcomm.Callsigns
  alias McEmcomm.Callsigns.License
  alias McEmcomm.Capabilities
  alias McEmcomm.Certifications
  alias McEmcomm.Courses
  alias McEmcomm.MCP.RateLimiter
  alias McEmcomm.Members
  alias McEmcomm.Members.Member
  alias McEmcomm.Storage
  alias McEmcommWeb.MapHelpers
  alias McEmcommWeb.ParamHelpers

  # Each lookup calls a third party (§34).
  @lookups_per_minute 10

  @impl true
  def mount(_params, _session, socket) do
    member = socket.assigns.current_scope.member

    socket =
      if member do
        assign_profile(socket, member)
      else
        socket
        |> put_flash(:error, "Only approved members have a profile.")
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
      # The call sign lookup on screen (§34): `nil`, or `{call_sign, answer}`.
      lookup: nil,
      tile_url: MapHelpers.tile_url()
    )
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active_net={@active_net}>
      <.header>My Profile</.header>

      <.form for={@form} id="profile-form" phx-change="validate" phx-submit="save" class="max-w-lg">
        <.input field={@form[:name]} label="Full name" required />
        <.input field={@form[:call_sign]} label="Call sign" />
        <div id="callsign-lookup" class="mb-3">
          <button
            id="callsign-lookup-button"
            type="button"
            phx-click="lookup_call_sign"
            class="btn btn-secondary btn-sm"
            aria-describedby="callsign-lookup-help"
          >
            Look up license
          </button>
          <p id="callsign-lookup-help" class="text-sm text-base-content/60 mt-1">
            Sends the call sign to callook.info or HamDB. Nothing changes until you choose to.
          </p>
          <div aria-live="polite">
            <.lookup_result :if={@lookup} lookup={@lookup} />
          </div>
        </div>
        <.input
          field={@form[:license_class]}
          type="select"
          label="License class"
          prompt="Select one"
          options={Enum.map(Member.license_classes(), &{Phoenix.Naming.humanize(&1), &1})}
        />
        <.input field={@form[:qth_address]} label="QTH address" />

        <fieldset id="emergency-contact" class="mt-6">
          <legend class="text-lg font-semibold">Emergency contact</legend>
          <p class="text-sm text-base-content/60">
            Optional. Who should we reach if something happens to you during a deployment?
          </p>
          <.input field={@form[:emergency_contact_name]} label="Contact name" />
          <.input field={@form[:emergency_contact_phone]} type="tel" label="Contact phone" />
          <.input
            field={@form[:emergency_contact_relation]}
            label="Relation to you"
            placeholder="Spouse, parent, neighbor…"
          />
        </fieldset>

        <.button phx-disable-with="Saving..." class="btn btn-primary mt-4">Save profile</.button>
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
            <div class="list-col-grow flex flex-col gap-3">
              <div class="flex flex-wrap items-center gap-2">
                <span class="font-medium">{course.name}</span>
                <span :if={mc = member_course(@member_courses, course.id)} class="contents">
                  <span :if={mc.completed_on} class="badge badge-sm badge-success">
                    Completed {mc.completed_on}
                  </span>
                  <span :if={mc.verified} class="badge badge-sm badge-info">Verified</span>
                </span>
              </div>
              <form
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
                    class="input w-full"
                  />
                </div>
                <div class="fieldset">
                  <.upload_field upload={@uploads[course_upload_name(course.id)]} label="Evidence" />
                </div>
                <.button class="btn btn-secondary mb-1">
                  Save<span class="sr-only">{course.name}</span>
                </.button>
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

  attr :lookup, :any, required: true

  defp lookup_result(%{lookup: {call_sign, {:ok, license}}} = assigns) do
    assigns = assign(assigns, call_sign: call_sign, license: license)

    ~H"""
    <div id="callsign-result" class="mt-2 rounded-box border border-base-300 p-3 text-sm">
      <p class="font-semibold">
        <span class="font-mono">{@call_sign}</span> · {@license.name || "No name listed"}
      </p>
      <p :if={@license.license_class}>
        License class: {Phoenix.Naming.humanize(@license.license_class)}
      </p>
      <p :if={@license.address}>Mailing address: {@license.address}</p>
      <p :if={@license.expires_on}>Expires: {@license.expires_on}</p>
      <p :if={License.expired?(@license)} id="callsign-expired" class="text-warning font-semibold">
        This license has expired. Operating isn't allowed until it is renewed.
      </p>
      <p :if={@license.source == :hamdb} class="text-base-content/60">
        From HamDB, which can be behind the FCC.
      </p>
      <p :if={@license.kind == :club} id="callsign-club" class="mt-2">
        This isn't a person's license, so there is nothing to fill in.
      </p>
      <div :if={@license.kind == :person} class="mt-2 flex flex-col items-start gap-2">
        <button
          id="callsign-fill"
          type="button"
          phx-click="fill_from_license"
          class="btn btn-secondary btn-sm"
        >
          Fill in the form
        </button>
        <p class="text-base-content/60">
          Fills in the name, license class, and address for you to review and save.
        </p>
        <%= if @license.point do %>
          <p id="callsign-point">
            Approximate location of the mailing address: {MapHelpers.lat(@license.point)}, {MapHelpers.lng(
              @license.point
            )}. Saving it shows it to approved members.
          </p>
          <button
            id="callsign-use-point"
            type="button"
            phx-click="use_license_point"
            class="btn btn-secondary btn-sm"
          >
            Save as my QTH location
          </button>
        <% end %>
      </div>
    </div>
    """
  end

  defp lookup_result(%{lookup: {call_sign, answer}} = assigns) do
    assigns = assign(assigns, message: lookup_message(answer, call_sign))

    ~H"""
    <p id="callsign-message" class="mt-2 text-sm">{@message}</p>
    """
  end

  defp lookup_message(:loading, call_sign), do: "Looking up #{call_sign}…"

  defp lookup_message(:not_found, call_sign),
    do: "#{call_sign} isn't in license records. Check for a typo."

  defp lookup_message(:unavailable, call_sign),
    do: "Couldn't check #{call_sign} right now. Try again later."

  defp lookup_message(:invalid, _call_sign), do: "Enter a call sign to look up."

  defp lookup_message({:rate_limited, seconds}, _call_sign),
    do: "Too many lookups. Try again in #{seconds} seconds."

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

    # A result for a call sign no longer in the field is taken down.
    lookup =
      case socket.assigns.lookup do
        {call_sign, _answer} = lookup ->
          if Callsigns.normalize(params["call_sign"]) == call_sign, do: lookup

        nil ->
          nil
      end

    {:noreply, assign(socket, form: form, lookup: lookup)}
  end

  def handle_event("lookup_call_sign", _params, socket) do
    typed = Phoenix.HTML.Form.input_value(socket.assigns.form, :call_sign)

    case Callsigns.normalize(typed) do
      nil -> {:noreply, assign(socket, lookup: {nil, :invalid})}
      call_sign -> {:noreply, start_lookup(socket, call_sign)}
    end
  end

  def handle_event("fill_from_license", _params, socket) do
    case socket.assigns.lookup do
      {_call_sign, {:ok, %License{kind: :person} = license}} ->
        found =
          for {key, value} <- [
                {"name", license.name},
                {"license_class", license.license_class},
                {"qth_address", license.address}
              ],
              value,
              into: %{},
              do: {key, to_string(value)}

        params = Map.merge(socket.assigns.form.params, found)

        form =
          socket.assigns.member
          |> Members.change_profile(params)
          |> Map.put(:action, :validate)
          |> to_form()

        {:noreply,
         socket
         |> assign(form: form)
         |> put_flash(:info, "Filled in from the license. Review it, then save your profile.")}

      _no_person_on_screen ->
        {:noreply, socket}
    end
  end

  # The point comes from the lookup held here, never from the event.
  def handle_event("use_license_point", _params, socket) do
    case socket.assigns.lookup do
      {_call_sign, {:ok, %License{point: %Geo.Point{} = point}}} ->
        {:noreply, socket} = save_qth_point(socket, point)
        {:noreply, put_flash(socket, :info, "QTH location saved.")}

      _no_point_on_screen ->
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
         |> assign(member: member, form: to_form(Members.change_profile(member)))}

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

  def handle_event("save_certification", %{"certification_id" => cert_id} = params, socket) do
    case ParamHelpers.known_id(socket.assigns.certifications, cert_id) do
      nil -> {:noreply, socket}
      cert_id -> save_certification(socket, cert_id, params)
    end
  end

  @impl true
  def handle_async(:callsign_lookup, result, socket) do
    case {result, socket.assigns.lookup} do
      {{:ok, {call_sign, answer}}, {call_sign, :loading}} ->
        {:noreply, assign(socket, lookup: {call_sign, answer})}

      {{:exit, _reason}, {call_sign, :loading}} ->
        {:noreply, assign(socket, lookup: {call_sign, :unavailable})}

      _superseded ->
        {:noreply, socket}
    end
  end

  defp start_lookup(socket, call_sign) do
    user_id = socket.assigns.current_scope.user.id

    case RateLimiter.check({:callsign_lookup, user_id}, @lookups_per_minute) do
      :ok ->
        socket
        |> assign(lookup: {call_sign, :loading})
        |> start_async(:callsign_lookup, fn -> {call_sign, Callsigns.lookup(call_sign)} end)

      {:error, retry_after} ->
        assign(socket, lookup: {call_sign, {:rate_limited, retry_after}})
    end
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
         |> assign(
           member_courses: Courses.list_member_courses(member.id),
           course_drafts: Map.delete(socket.assigns.course_drafts, course_id)
         )}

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
         |> assign(member: member, form: form)
         |> MapHelpers.push_point("qth-map", point)}

      {:error, changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end
end
