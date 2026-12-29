defmodule McEmcomm.McEmcommFixtures do
  @moduledoc "Test helpers for the domain contexts (Members, Operations, Assets, Sightings)."

  alias McEmcomm.Accounts.Scope
  alias McEmcomm.AccountsFixtures
  alias McEmcomm.Assets
  alias McEmcomm.Capabilities
  alias McEmcomm.Certifications
  alias McEmcomm.Content
  alias McEmcomm.Courses
  alias McEmcomm.Locations
  alias McEmcomm.Members
  alias McEmcomm.Net
  alias McEmcomm.Operations
  alias McEmcomm.Repo

  @doc "A user + approved member, plus the admin user who approved them."
  def member_fixture(attrs \\ %{}) do
    user = AccountsFixtures.user_fixture()

    admin =
      AccountsFixtures.user_fixture() |> Ecto.Changeset.change(is_admin: true) |> Repo.update!()

    {:ok, member} =
      Members.create_member(Map.merge(%{user_id: user.id, name: "Test Member"}, attrs))

    {:ok, member} = Members.transition_status(member, :approved, admin)
    %{member | user: user}
  end

  @doc "A user + pending member (not yet approved)."
  def pending_member_fixture(attrs \\ %{}) do
    user = AccountsFixtures.user_fixture()

    {:ok, member} =
      Members.create_member(Map.merge(%{user_id: user.id, name: "Pending Member"}, attrs))

    %{member | user: user}
  end

  @doc "A user with `is_admin: true`, wrapped in a scope."
  def admin_scope_fixture do
    user =
      AccountsFixtures.user_fixture() |> Ecto.Changeset.change(is_admin: true) |> Repo.update!()

    Scope.for_user(user)
  end

  def member_scope_fixture(attrs \\ %{}) do
    member = member_fixture(attrs)
    Scope.for_user(member.user)
  end

  def asset_fixture(attrs \\ %{}) do
    {:ok, asset} =
      Assets.create_asset(Map.merge(%{name: "Test Asset #{System.unique_integer()}"}, attrs))

    asset
  end

  @doc """
  An operation with one location at `{lat, lng}` (default: Rochester, NY),
  active "now" (starts 1 hour ago, ends in 1 hour) unless overridden.
  """
  def operation_fixture(attrs \\ %{}, location_attrs \\ %{}) do
    creator = AccountsFixtures.user_fixture()
    now = DateTime.utc_now()

    operation_attrs =
      Map.merge(
        %{
          "title" => "Test Operation #{System.unique_integer()}",
          "starts_at" => DateTime.add(now, -3600, :second),
          "ends_at" => DateTime.add(now, 3600, :second),
          "visibility" => "members",
          "created_by_id" => creator.id
        },
        attrs
      )

    location_attrs =
      Map.merge(
        %{
          "name" => "Primary Site",
          "point" => %Geo.Point{coordinates: {-77.6088, 43.1566}, srid: 4326},
          "geofence_radius_m" => 500
        },
        location_attrs
      )

    {:ok, operation} =
      Operations.create_operation_with_locations(operation_attrs, [location_attrs])

    operation
  end

  @doc "An attachment record on `operation` (no object is stored; storage is mocked)."
  def operation_attachment_fixture(operation, attrs \\ %{}) do
    {:ok, attachment} =
      Operations.create_operation_attachment(
        Map.merge(
          %{
            operation_id: operation.id,
            key: "operation-attachments/#{System.unique_integer([:positive])}.gpx",
            filename: "course.gpx",
            content_type: "application/gpx+xml",
            description: "Course",
            uploaded_by_id: operation.created_by_id
          },
          attrs
        )
      )

    attachment
  end

  @doc "The contents of a GPX file under `test/support/fixtures/gpx`."
  def gpx_fixture(name),
    do: File.read!(Path.expand(Path.join("gpx", name), __DIR__))

  def document_fixture(attrs \\ %{}) do
    {:ok, document} =
      Content.create_document(
        Map.merge(
          %{
            title: "Test Document #{System.unique_integer()}",
            key: "documents/test-#{System.unique_integer()}.pdf",
            filename: "test.pdf",
            content_type: "application/pdf"
          },
          attrs
        )
      )

    document
  end

  # Names and sort orders are unique in the database, and a sandbox holds each
  # one until its test ends, so async tests that share values can deadlock. A
  # module that sets either one, or reorders positions (which writes 1..n), must
  # be in `group: :positions`. The default sort order starts above those values.
  def position_fixture(attrs \\ %{}) do
    {:ok, position} =
      Members.create_position(
        Map.merge(
          %{
            name: "Test Position #{System.unique_integer()}",
            sort_order: 1_000 + System.unique_integer([:positive, :monotonic])
          },
          attrs
        )
      )

    position
  end

  def capability_fixture(attrs \\ %{}) do
    {:ok, capability} =
      Capabilities.create_capability(
        Map.merge(%{name: "Test Capability #{System.unique_integer()}"}, attrs)
      )

    capability
  end

  def course_fixture(attrs \\ %{}) do
    {:ok, course} =
      Courses.create_course(Map.merge(%{name: "Test Course #{System.unique_integer()}"}, attrs))

    course
  end

  def certification_fixture(attrs \\ %{}) do
    {:ok, certification} =
      Certifications.create_certification(
        Map.merge(%{name: "Test Certification #{System.unique_integer()}"}, attrs)
      )

    certification
  end

  # The keyword is unique per test: the partial unique index on active nets
  # would otherwise block one async sandbox on another's uncommitted row.
  def net_session_fixture(member, attrs \\ %{}) do
    attrs =
      Map.merge(
        %{
          "name" => "Test Net #{System.unique_integer()}",
          "aprs_keyword" => unique_aprs_keyword()
        },
        attrs
      )

    {:ok, session} = Net.start_session(member, attrs)
    session
  end

  def unique_aprs_keyword, do: "NET#{System.unique_integer([:positive])}"

  @doc "A parsed APRS position report, as `McEmcomm.Aprs.Packet.position_report/1` returns it."
  def aprs_position_fixture(attrs \\ %{}) do
    Map.merge(
      %{station: "W2XYZ-9", call_sign: "W2XYZ", ssid: "9", point: geo_point(), comment: ""},
      attrs
    )
  end

  @doc "A 2 m repeater unless overridden."
  def frequency_fixture(attrs \\ %{}) do
    {:ok, frequency} =
      %{
        band: :"2m",
        channel_name: "Repeater #{System.unique_integer([:positive])}",
        configuration: "Repeater",
        rx_frequency: "146.94",
        rx_width: :W,
        tx_frequency: "146.34",
        tx_width: :W,
        tx_tone: "110.9",
        mode: :A,
        remarks: "Linked"
      }
      |> Map.merge(attrs)
      |> McEmcomm.Frequencies.create_frequency()

    frequency
  end

  def default_location_fixture(attrs \\ %{}) do
    {:ok, location} =
      Locations.create_default_location(
        Map.merge(
          %{
            name: "Test Location #{System.unique_integer()}",
            point: %Geo.Point{coordinates: {-77.6088, 43.1566}, srid: 4326}
          },
          attrs
        )
      )

    location
  end

  @doc "A `%Geo.Point{}` for tests; defaults to Rochester, NY."
  def geo_point(lng \\ -77.6088, lat \\ 43.1566) do
    %Geo.Point{coordinates: {lng, lat}, srid: 4326}
  end
end
