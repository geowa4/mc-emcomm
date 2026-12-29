defmodule McEmcommWeb.AppLive.ProfileTest do
  use McEmcommWeb.ConnCase, async: true

  import Mox
  import Phoenix.LiveViewTest

  alias McEmcomm.Capabilities
  alias McEmcomm.Certifications
  alias McEmcomm.Courses
  alias McEmcomm.McEmcommFixtures
  alias McEmcomm.Members
  alias McEmcomm.StorageMock

  setup :verify_on_exit!

  test "redirects a logged-in user with no member profile", %{conn: conn} do
    user = McEmcomm.AccountsFixtures.user_fixture()
    assert {:error, {:redirect, %{to: "/"}}} = conn |> log_in_user(user) |> live(~p"/app")
  end

  test "updates profile fields", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()
    conn = log_in_user(conn, member.user)
    {:ok, lv, _html} = live(conn, ~p"/app/profile")

    html =
      lv
      |> form("#profile-form",
        member: %{name: "New Name", call_sign: "w2new", license_class: "general"}
      )
      |> render_submit()

    assert html =~ "Profile updated"
    assert html =~ "New Name"
    assert html =~ "W2NEW"
  end

  test "saves an optional emergency contact", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()
    conn = log_in_user(conn, member.user)
    {:ok, lv, _html} = live(conn, ~p"/app/profile")

    assert has_element?(lv, "#emergency-contact")

    lv
    |> form("#profile-form",
      member: %{
        emergency_contact_name: " Pat Example ",
        emergency_contact_phone: "(585) 555-0100",
        emergency_contact_relation: "Spouse"
      }
    )
    |> render_submit()

    updated = McEmcomm.Members.get_member!(member.id)
    assert updated.emergency_contact_name == "Pat Example"
    assert updated.emergency_contact_phone == "(585) 555-0100"
    assert updated.emergency_contact_relation == "Spouse"
  end

  test "a partial emergency contact is rejected", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()
    conn = log_in_user(conn, member.user)
    {:ok, lv, _html} = live(conn, ~p"/app/profile")

    html =
      lv
      |> form("#profile-form", member: %{emergency_contact_name: "Pat Example"})
      |> render_submit()

    refute html =~ "Profile updated"
    assert html =~ "can&#39;t be blank"
    assert McEmcomm.Members.get_member!(member.id).emergency_contact_name == nil
  end

  test "dropping a pin persists the QTH point", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()
    conn = log_in_user(conn, member.user)
    {:ok, lv, _html} = live(conn, ~p"/app/profile")

    render_hook(lv, "point_selected", %{"lat" => 43.15, "lng" => -77.6})

    updated = McEmcomm.Members.get_member!(member.id)
    assert %Geo.Point{} = updated.qth_point
  end

  test "typed coordinates persist the QTH point and move the pin", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()
    conn = log_in_user(conn, member.user)
    {:ok, lv, _html} = live(conn, ~p"/app/profile")

    assert has_element?(lv, "#qth-map[role='application'][aria-label]")

    lv
    |> form("#qth-map-coordinates", %{"lat" => "43.15", "lng" => "-77.6"})
    |> render_submit()

    assert_push_event(lv, "picker:set_point", %{id: "qth-map", lat: 43.15, lng: -77.6})
    assert McEmcomm.Members.get_member!(member.id).qth_point.coordinates == {-77.6, 43.15}
  end

  test "capability checkboxes are labelled by the capability name", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()
    capability = McEmcommFixtures.capability_fixture(%{name: "APRS"})
    conn = log_in_user(conn, member.user)
    {:ok, lv, _html} = live(conn, ~p"/app/profile")

    assert has_element?(lv, "label[for='capability-#{capability.id}']", "APRS")
    assert has_element?(lv, "input#capability-#{capability.id}")
  end

  test "capability toggles are switches with a short name and a description", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()

    capability =
      McEmcommFixtures.capability_fixture(%{name: "APRS", description: "Position beacons."})

    conn = log_in_user(conn, member.user)
    {:ok, lv, _html} = live(conn, ~p"/app/profile")

    assert has_element?(
             lv,
             "section#capabilities-section[aria-labelledby='capabilities-heading']"
           )

    assert has_element?(
             lv,
             "input#capability-#{capability.id}[role='switch']" <>
               "[aria-labelledby='capability-name-#{capability.id}']" <>
               "[aria-describedby='capability-description-#{capability.id}']"
           )

    assert has_element?(lv, "#capability-name-#{capability.id}", "APRS")
    assert has_element?(lv, "#capability-description-#{capability.id}", "Position beacons.")
  end

  test "toggling a capability announces the change", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()
    capability = McEmcommFixtures.capability_fixture(%{name: "APRS"})
    conn = log_in_user(conn, member.user)
    {:ok, lv, _html} = live(conn, ~p"/app/profile")

    lv |> element("input[phx-value-id='#{capability.id}']") |> render_click()
    assert has_element?(lv, "#flash-group", "APRS added to your capabilities.")

    lv |> element("input[phx-value-id='#{capability.id}']") |> render_click()
    assert has_element?(lv, "#flash-group", "APRS removed from your capabilities.")
  end

  test "toggling a capability adds and removes it", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()
    capability = McEmcommFixtures.capability_fixture(%{name: "APRS"})
    conn = log_in_user(conn, member.user)
    {:ok, lv, _html} = live(conn, ~p"/app/profile")

    lv |> element("input[phx-value-id='#{capability.id}']") |> render_click()
    assert [%{capability_id: cap_id}] = Capabilities.list_member_capabilities(member.id)
    assert cap_id == capability.id

    lv |> element("input[phx-value-id='#{capability.id}']") |> render_click()
    assert Capabilities.list_member_capabilities(member.id) == []
  end

  test "empty catalogs tell a member nothing has been published yet", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()
    conn = log_in_user(conn, member.user)
    {:ok, lv, _html} = live(conn, ~p"/app/profile")

    assert has_element?(lv, "#capabilities-empty", "this is where you'll record yours")
    assert has_element?(lv, "#courses-empty", "this is where you'll record yours")
    assert has_element?(lv, "#certifications-empty", "this is where you'll record yours")
    refute has_element?(lv, "#capabilities-empty a")
  end

  test "empty catalogs point an admin at the pages that fill them", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()

    admin_user =
      member.user |> Ecto.Changeset.change(is_admin: true) |> McEmcomm.Repo.update!()

    conn = log_in_user(conn, admin_user)
    {:ok, lv, _html} = live(conn, ~p"/app/profile")

    assert has_element?(lv, "#capabilities-empty a[href='/admin/capabilities']")
    assert has_element?(lv, "#courses-empty a[href='/admin/courses']")
    assert has_element?(lv, "#certifications-empty a[href='/admin/certifications']")
  end

  test "a populated catalog shows no empty state", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()
    McEmcommFixtures.capability_fixture()
    McEmcommFixtures.course_fixture()
    McEmcommFixtures.certification_fixture()
    conn = log_in_user(conn, member.user)
    {:ok, lv, _html} = live(conn, ~p"/app/profile")

    refute has_element?(lv, "#capabilities-empty")
    refute has_element?(lv, "#courses-empty")
    refute has_element?(lv, "#certifications-empty")
  end

  # The LiveView client only tracks a chosen file when the form (or input)
  # binds phx-change; without it the file is never uploaded and Save silently
  # records the date alone.
  test "course and certification rows bind phx-change so file picks are tracked", %{
    conn: conn
  } do
    member = McEmcommFixtures.member_fixture()
    course = McEmcommFixtures.course_fixture()
    cert = McEmcommFixtures.certification_fixture()
    conn = log_in_user(conn, member.user)
    {:ok, lv, _html} = live(conn, ~p"/app/profile")

    assert has_element?(lv, "#course-form-#{course.id}[phx-change]")
    assert has_element?(lv, "#certification-form-#{cert.id}[phx-change]")
  end

  test "a typed date survives the re-render a change triggers", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()
    course = McEmcommFixtures.course_fixture()
    cert = McEmcommFixtures.certification_fixture()
    conn = log_in_user(conn, member.user)
    {:ok, lv, _html} = live(conn, ~p"/app/profile")

    lv
    |> element("#course-form-#{course.id}")
    |> render_change(%{"completed_on" => "2026-01-15"})

    lv
    |> element("#certification-form-#{cert.id}")
    |> render_change(%{"issued_on" => "2026-02-01"})

    assert has_element?(lv, "#course-completed-on-#{course.id}[value='2026-01-15']")
    assert has_element?(lv, "#certification-issued-on-#{cert.id}[value='2026-02-01']")
    assert Courses.list_member_courses(member.id) == []
  end

  test "a change naming a course the page never rendered is ignored", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()
    conn = log_in_user(conn, member.user)
    {:ok, lv, _html} = live(conn, ~p"/app/profile")

    render_change(lv, "validate_course", %{"course_id" => "987654321", "completed_on" => "x"})

    render_change(lv, "validate_certification", %{"certification_id" => "../", "issued_on" => "x"})

    assert has_element?(lv, "#courses-empty")
  end

  test "an event naming a course the page never rendered is ignored", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()
    conn = log_in_user(conn, member.user)
    {:ok, lv, _html} = live(conn, ~p"/app/profile")

    # The id is interpolated into the per-record upload name, so an unknown one
    # would mint an atom and then raise on the missing upload config.
    render_submit(lv, "save_course", %{"course_id" => "987654321"})
    render_submit(lv, "save_course", %{"course_id" => "../../etc"})

    assert Courses.list_member_courses(member.id) == []
  end

  test "saving a course records completion", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()
    course = McEmcommFixtures.course_fixture(%{name: "IS-100"})
    conn = log_in_user(conn, member.user)
    {:ok, lv, _html} = live(conn, ~p"/app/profile")

    html =
      lv
      |> element("form[phx-value-course_id='#{course.id}']")
      |> render_submit(%{"completed_on" => "2026-01-15"})

    assert html =~ "Completed 2026-01-15"
    assert has_element?(lv, "#flash-group", "IS-100 saved.")
    assert [mc] = Courses.list_member_courses(member.id)
    assert mc.completed_on == ~D[2026-01-15]
  end

  describe "a course with evidence on file" do
    setup %{conn: conn} do
      member = McEmcommFixtures.member_fixture()
      course = McEmcommFixtures.course_fixture(%{name: "IS-100"})

      {:ok, _} =
        Courses.add_member_course(%{
          member_id: member.id,
          course_id: course.id,
          completed_on: ~D[2026-01-15],
          evidence_key: "member-uploads/proof.pdf",
          evidence_filename: "proof.pdf",
          evidence_content_type: "application/pdf"
        })

      {:ok, lv, _html} = conn |> log_in_user(member.user) |> live(~p"/app/profile")
      %{lv: lv, member: member, course: course}
    end

    test "shows the date and a link to the file instead of the form", ctx do
      %{lv: lv, course: course} = ctx
      assert has_element?(lv, "#course-record-#{course.id}", "Completed 2026-01-15")
      assert has_element?(lv, "#course-evidence-#{course.id}.truncate[title='proof.pdf']")
      refute has_element?(lv, "#course-form-#{course.id}")

      expect(StorageMock, :presign_download_url, fn "member-uploads/proof.pdf" ->
        "https://bucket.example.com/proof.pdf?signed=1"
      end)

      assert {:error, {:redirect, %{to: "https://bucket.example.com/proof.pdf?signed=1"}}} =
               lv |> element("#course-evidence-#{course.id}", "proof.pdf") |> render_click()
    end

    test "Update reopens the form, and saving closes it and keeps the file", ctx do
      %{lv: lv, member: member, course: course} = ctx
      lv |> element("#course-update-#{course.id}") |> render_click()
      refute has_element?(lv, "#course-update-#{course.id}")
      assert has_element?(lv, "#course-completed-on-#{course.id}[value='2026-01-15']")

      lv
      |> element("#course-form-#{course.id}")
      |> render_submit(%{"completed_on" => "2026-02-01"})

      refute has_element?(lv, "#course-form-#{course.id}")
      assert has_element?(lv, "#courses", "Completed 2026-02-01")

      assert [%{evidence_key: "member-uploads/proof.pdf"}] =
               Courses.list_member_courses(member.id)
    end

    test "Cancel discards the typed date and the chosen file", %{lv: lv, course: course} do
      stub(StorageMock, :presign_upload, fn _key, _type ->
        %{url: "https://bucket.example.com", fields: %{}}
      end)

      lv |> element("#course-update-#{course.id}") |> render_click()

      lv
      |> element("#course-form-#{course.id}")
      |> render_change(%{"completed_on" => "2026-02-01"})

      lv
      |> file_input("#course-form-#{course.id}", :"course_evidence_#{course.id}", [
        %{name: "new.pdf", content: "a", type: "application/pdf"}
      ])
      |> render_upload("new.pdf")

      lv |> element("#course-cancel-#{course.id}") |> render_click()
      refute has_element?(lv, "#course-form-#{course.id}")
      assert has_element?(lv, "#courses", "Completed 2026-01-15")

      lv |> element("#course-update-#{course.id}") |> render_click()
      assert has_element?(lv, "#course-completed-on-#{course.id}[value='2026-01-15']")

      lv
      |> element("#course-form-#{course.id}")
      |> render_submit(%{"completed_on" => "2026-01-15"})

      assert has_element?(lv, "#course-evidence-#{course.id}", "proof.pdf")
    end
  end

  test "a new upload replaces the form with its link once saved", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()
    course = McEmcommFixtures.course_fixture(%{name: "IS-100"})
    {:ok, lv, _html} = conn |> log_in_user(member.user) |> live(~p"/app/profile")

    expect(StorageMock, :presign_upload, fn _key, _type ->
      %{url: "https://bucket.example.com", fields: %{}}
    end)

    lv
    |> file_input("#course-form-#{course.id}", :"course_evidence_#{course.id}", [
      %{name: "proof.pdf", content: "a", type: "application/pdf"}
    ])
    |> render_upload("proof.pdf")

    lv
    |> element("#course-form-#{course.id}")
    |> render_submit(%{"completed_on" => "2026-01-15"})

    refute has_element?(lv, "#course-form-#{course.id}")
    assert has_element?(lv, "#course-evidence-#{course.id}", "proof.pdf")
    assert has_element?(lv, "#courses", "Completed 2026-01-15")
  end

  test "course and certification rows are landmarks with distinctly named save buttons", %{
    conn: conn
  } do
    member = McEmcommFixtures.member_fixture()
    course = McEmcommFixtures.course_fixture(%{name: "IS-100"})
    cert = McEmcommFixtures.certification_fixture(%{name: "COML"})
    conn = log_in_user(conn, member.user)
    {:ok, lv, _html} = live(conn, ~p"/app/profile")

    assert has_element?(lv, "section#courses-section[aria-labelledby='courses-heading']")

    assert has_element?(
             lv,
             "section#certifications-section[aria-labelledby='certifications-heading']"
           )

    assert has_element?(lv, "#course-form-#{course.id} button .sr-only", "IS-100")
    assert has_element?(lv, "#certification-form-#{cert.id} button .sr-only", "COML")
    assert has_element?(lv, "label[for='course-completed-on-#{course.id}']", "Completed on")
    assert has_element?(lv, "label[for='certification-issued-on-#{cert.id}']", "Issued on")
  end

  test "a rejected course upload is reported beneath the file picker", %{conn: conn} do
    member = McEmcommFixtures.member_fixture()
    course = McEmcommFixtures.course_fixture(%{name: "IS-100"})
    conn = log_in_user(conn, member.user)
    {:ok, lv, _html} = live(conn, ~p"/app/profile")

    upload =
      file_input(lv, "#course-form-#{course.id}", :"course_evidence_#{course.id}", [
        %{name: "a.pdf", content: "a", type: "application/pdf"},
        %{name: "b.pdf", content: "b", type: "application/pdf"}
      ])

    _ = render_upload(upload, "a.pdf")

    assert has_element?(lv, "#course-form-#{course.id} input[type='file'][aria-invalid='true']")
    assert has_element?(lv, "#course-form-#{course.id} .text-error", "Choose a single file.")
  end

  test "saving a certification records the issue date and shows the prerequisite status", %{
    conn: conn
  } do
    prereq_course = McEmcommFixtures.course_fixture(%{name: "AUXCOMM"})

    certification =
      McEmcommFixtures.certification_fixture(%{
        name: "AUXC",
        prerequisite_course_id: prereq_course.id
      })

    member = McEmcommFixtures.member_fixture()
    conn = log_in_user(conn, member.user)
    {:ok, lv, html} = live(conn, ~p"/app/profile")

    assert html =~ "not yet"

    html =
      lv
      |> element("form[phx-value-certification_id='#{certification.id}']")
      |> render_submit(%{"issued_on" => "2026-02-01"})

    assert [mc] = Certifications.list_member_certifications(member.id)
    assert mc.issued_on == ~D[2026-02-01]
    refute html =~ "Certification error"
  end

  describe "a pending member" do
    setup %{conn: conn} do
      member = McEmcommFixtures.pending_member_fixture(%{call_sign: "W2PND"})
      capability = McEmcommFixtures.capability_fixture(%{name: "HF voice"})
      {:ok, lv, _html} = conn |> log_in_user(member.user) |> live(~p"/app/profile")
      %{lv: lv, member: member, capability: capability}
    end

    test "updates their profile and stays pending", ctx do
      %{lv: lv, member: member, capability: capability} = ctx
      assert has_element?(lv, "#profile-pending", "waiting for approval")
      assert has_element?(lv, "#user-menu-profile")
      assert has_element?(lv, "#mobile-menu-profile")

      lv |> form("#profile-form", member: %{name: "New Name"}) |> render_submit()
      lv |> element("#capability-#{capability.id}") |> render_click()

      assert %{name: "New Name", status: :pending} = Members.get_member!(member.id)
      assert [_] = Capabilities.list_member_capabilities(member.id)
    end

    # SPEC §34: they must not be given the licensee's address. No lookup is
    # expected on the mock, so one would fail the test.
    test "is not offered license sync, and forcing it looks nothing up", %{lv: lv} do
      refute has_element?(lv, "#license-sync")
      render_click(lv, "sync_license")
      refute render_async(lv) =~ "Proposed changes"
    end

    test "rejected while the page is open, saves nothing more", %{lv: lv, member: member} do
      admin = McEmcommFixtures.admin_scope_fixture().user
      {:ok, _} = Members.transition_status(member, :rejected, admin, "No")

      result = lv |> form("#profile-form", member: %{name: "New Name"}) |> render_submit()

      assert {:error, {:redirect, %{to: "/"}}} = result
      assert Members.get_member!(member.id).name == member.name
    end
  end

  describe "sync from license" do
    setup %{conn: conn} do
      member = McEmcommFixtures.member_fixture(%{call_sign: "W9PAA"})
      {:ok, lv, _html} = conn |> log_in_user(member.user) |> live(~p"/app/profile")

      %{lv: lv, member: member}
    end

    defp sync(lv, body) do
      Mox.expect(McEmcomm.CallsignMock, :fetch, fn :callook, "W9PAA" -> {:ok, body} end)
      lv |> element("#license-sync-button") |> render_click()
      render_async(lv)
    end

    test "saves the ticked changes once accepted", %{lv: lv, member: member} do
      lv |> form("#profile-form", member: %{emergency_contact_name: "Pat"}) |> render_change()
      sync(lv, McEmcomm.CallsignFixtures.callook_person())

      assert has_element?(lv, "#license-sync-form", "Jordan Q McSample")
      assert has_element?(lv, "#license-change-name[checked]")
      assert has_element?(lv, "#license-change-qth_point")
      refute has_element?(lv, "#license-change-qth_point[checked]")
      assert Members.get_member!(member.id).name == member.name

      # Leaving the name out sticks, and the location is left out by default.
      fields = ["license_class", "qth_address"]
      render_change(element(lv, "#license-sync-form"), %{"fields" => fields})
      refute has_element?(lv, "#license-change-name[checked]")
      render_submit(element(lv, "#license-sync-form"), %{"fields" => fields})

      saved = Members.get_member!(member.id)
      assert %{license_class: :amateur_extra, qth_point: nil} = saved
      assert saved.qth_address == "1 EXAMPLE ST, ROCHESTER, NY 14604"
      assert saved.name == member.name
      refute has_element?(lv, "#license-sync-review")

      # The form shows what was synced and keeps what was not yet saved.
      assert has_element?(lv, "#profile-form option[value='amateur_extra'][selected]")
      assert has_element?(lv, "#emergency-contact input[value='Pat']")
    end

    test "saves the location when it is ticked", %{lv: lv, member: member} do
      sync(lv, McEmcomm.CallsignFixtures.callook_person())
      render_submit(element(lv, "#license-sync-form"), %{"fields" => ["qth_point"]})

      assert Members.get_member!(member.id).qth_point.coordinates == {-77.61, 43.16}
      assert_push_event(lv, "picker:set_point", %{id: "qth-map", lat: 43.16, lng: -77.61})
    end

    test "saves nothing when cancelled or with nothing ticked", %{lv: lv, member: member} do
      sync(lv, McEmcomm.CallsignFixtures.callook_person())
      render_submit(lv, "accept_license_changes", %{"fields" => ["status"]})
      assert has_element?(lv, "#license-sync-error", "Choose at least one")

      lv |> element("#license-sync-form button", "Cancel") |> render_click()
      refute has_element?(lv, "#license-sync-review")
      assert Members.get_member!(member.id).name == member.name
    end

    test "has nothing to accept for a club, and shows an expired license", %{lv: lv} do
      club =
        Map.put(McEmcomm.CallsignFixtures.callook_club(), "otherInfo", %{
          "expiryDate" => "01/01/2020"
        })

      sync(lv, club)

      assert has_element?(lv, "#license-club")
      assert has_element?(lv, "#license-expired")
      refute has_element?(lv, "#license-sync-form")
    end

    test "says why there is nothing to compare", %{lv: lv} do
      sync(lv, %{"status" => "INVALID"})
      assert has_element?(lv, "#license-sync-message", "isn't in license records")

      lv |> form("#profile-form", member: %{call_sign: "W9PAC"}) |> render_change()
      lv |> element("#license-sync-button") |> render_click()
      assert has_element?(lv, "#license-sync-message", "Save your new call sign first")
    end

    test "events with nothing on screen do nothing", %{lv: lv, member: member} do
      render_click(lv, "choose_license_changes", %{"fields" => ["name"]})
      render_click(lv, "accept_license_changes", %{"fields" => ["name"], "name" => "Mallory"})
      assert Members.get_member!(member.id).name == member.name
    end
  end
end
