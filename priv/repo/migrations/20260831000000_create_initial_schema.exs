defmodule McEmcomm.Repo.Migrations.CreateInitialSchema do
  use Ecto.Migration

  # Baseline migration for a fresh install. The app was not live when the
  # pre-launch migration history (last squashed on 2026-12-20) was collapsed
  # into this file, so the schema is created directly in its intended shape
  # and every index is built inside the transaction (the tables are empty).
  # Leadership positions are relational; there is no members.role column.
  # Every position is single-holder, enforced by the unique index on
  # member_positions.position_id. The positions table starts empty: admins
  # manage the catalog at /admin/positions, and dev data comes from seeds.exs.
  # Secrets never land here in the clear: TOTP recovery codes, OAuth client
  # secrets, authorization codes and tokens are stored as SHA-256 digests.

  def change do
    execute "CREATE EXTENSION IF NOT EXISTS citext", ""
    execute "CREATE EXTENSION IF NOT EXISTS postgis", ""

    # ## Accounts

    create table(:users) do
      add :email, :citext, null: false
      add :hashed_password, :string
      add :confirmed_at, :utc_datetime
      add :is_admin, :boolean, null: false, default: false
      # Optional TOTP two-factor authentication.
      add :totp_secret, :binary
      add :totp_confirmed_at, :utc_datetime
      add :totp_last_used_at, :utc_datetime
      # Account merging (SPEC.md §29): a merged-away account is deactivated.
      add :deactivated_at, :utc_datetime
      add :merged_into_id, references(:users, on_delete: :nilify_all)

      timestamps(type: :utc_datetime)
    end

    create unique_index(:users, [:email])

    # Additional email addresses (SPEC.md §7.29, §29).
    create table(:users_emails) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :email, :citext, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:users_emails, [:email])
    create index(:users_emails, [:user_id])

    create table(:users_recovery_codes) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :hashed_code, :binary, null: false
      add :used_at, :utc_datetime

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create unique_index(:users_recovery_codes, [:user_id, :hashed_code])

    create table(:users_tokens) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :token, :binary, null: false
      add :context, :string, null: false
      add :sent_to, :string
      add :authenticated_at, :utc_datetime

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create index(:users_tokens, [:user_id])
    create unique_index(:users_tokens, [:context, :token])

    # ## MCP connector OAuth 2.1 (SPEC.md §28, §7.25–§7.27)
    #
    # `client_id` is a string rather than a foreign key because the optional
    # static client configured from the environment has no row.

    create table(:oauth_clients) do
      add :client_id, :string, null: false
      add :hashed_secret, :binary
      add :client_name, :string
      add :redirect_uris, {:array, :string}, null: false, default: []
      add :token_endpoint_auth_method, :string, null: false
      add :grant_types, {:array, :string}, null: false, default: []
      add :response_types, {:array, :string}, null: false, default: []
      add :application_type, :string

      timestamps(type: :utc_datetime)
    end

    create unique_index(:oauth_clients, [:client_id])

    create table(:oauth_authorization_codes) do
      add :hashed_code, :binary, null: false
      add :client_id, :string, null: false
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :redirect_uri, :string, null: false
      add :code_challenge, :string, null: false
      add :resource, :string, null: false
      add :scopes, {:array, :string}, null: false, default: []
      add :expires_at, :utc_datetime, null: false
      add :used_at, :utc_datetime

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create unique_index(:oauth_authorization_codes, [:hashed_code])
    create index(:oauth_authorization_codes, [:user_id])

    create table(:oauth_tokens) do
      add :hashed_token, :binary, null: false
      add :kind, :string, null: false
      add :client_id, :string, null: false
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :scopes, {:array, :string}, null: false, default: []
      add :audience, :string, null: false
      add :family_id, :uuid, null: false
      add :expires_at, :utc_datetime, null: false
      add :revoked_at, :utc_datetime

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create unique_index(:oauth_tokens, [:hashed_token])
    create index(:oauth_tokens, [:family_id])
    create index(:oauth_tokens, [:user_id])

    # ## Inbound webhooks

    create table(:webhook_events) do
      add :svix_id, :string, null: false
      add :event_type, :string
      timestamps(type: :utc_datetime, updated_at: false)
    end

    create unique_index(:webhook_events, [:svix_id])

    # ## Members & leadership positions

    create table(:members) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :call_sign, :citext
      add :name, :string, null: false
      add :qth_address, :text
      add :qth_point, :"geography(Point,4326)"
      add :license_class, :string
      add :status, :string, null: false, default: "pending"
      add :emergency_contact_name, :string
      add :emergency_contact_phone, :string
      add :emergency_contact_relation, :string

      timestamps(type: :utc_datetime)
    end

    create unique_index(:members, [:user_id])

    create unique_index(:members, [:call_sign],
             name: :members_call_sign_index,
             where: "call_sign IS NOT NULL"
           )

    create index(:members, [:qth_point], using: :gist)
    create index(:members, [:status])

    # The approved-member directory, ordered by name (SPEC.md §7.2, §30).
    create index(:members, [:name, :id],
             name: :members_directory_name_index,
             where: "status = 'approved'"
           )

    create table(:positions) do
      add :name, :string, null: false
      add :sort_order, :integer, null: false
      add :grants_admin, :boolean, null: false, default: false
      # Holders are emailed when a new member registers.
      add :notify_on_new_member, :boolean, null: false, default: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:positions, [:name])
    create unique_index(:positions, [:sort_order])
    create constraint(:positions, :sort_order_positive, check: "sort_order > 0")

    create table(:member_positions) do
      add :member_id, references(:members, on_delete: :delete_all), null: false
      add :position_id, references(:positions, on_delete: :delete_all), null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:member_positions, [:position_id])
    create index(:member_positions, [:member_id])

    create table(:membership_audit) do
      add :member_id, references(:members, on_delete: :delete_all), null: false
      add :actor_user_id, references(:users, on_delete: :nothing), null: false
      add :from_status, :string, null: false
      add :to_status, :string, null: false
      add :reason, :text

      add :inserted_at, :utc_datetime_usec, null: false, default: fragment("now()")
    end

    create index(:membership_audit, [:member_id])

    # ## Capabilities

    create table(:capabilities) do
      add :name, :citext, null: false
      add :code, :string
      add :description, :text
      add :active, :boolean, null: false, default: true

      timestamps(type: :utc_datetime)
    end

    create unique_index(:capabilities, [:name])

    create table(:member_capabilities) do
      add :member_id, references(:members, on_delete: :delete_all), null: false
      add :capability_id, references(:capabilities, on_delete: :delete_all), null: false
      add :notes, :text

      timestamps(type: :utc_datetime)
    end

    create unique_index(:member_capabilities, [:member_id, :capability_id])

    # ## Courses & certifications

    create table(:courses) do
      add :name, :citext, null: false
      add :code, :string
      add :description, :text
      add :active, :boolean, null: false, default: true

      timestamps(type: :utc_datetime)
    end

    create unique_index(:courses, [:name])

    create table(:member_courses) do
      add :member_id, references(:members, on_delete: :delete_all), null: false
      add :course_id, references(:courses, on_delete: :delete_all), null: false
      add :completed_on, :date
      add :evidence_key, :string
      add :evidence_filename, :string
      add :evidence_content_type, :string
      add :verified, :boolean, null: false, default: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:member_courses, [:member_id, :course_id])

    create table(:certifications) do
      add :name, :citext, null: false
      add :code, :string
      add :description, :text
      add :prerequisite_course_id, references(:courses, on_delete: :nilify_all)
      add :requires_task_book, :boolean, null: false, default: true
      add :active, :boolean, null: false, default: true

      timestamps(type: :utc_datetime)
    end

    create unique_index(:certifications, [:name])
    create index(:certifications, [:prerequisite_course_id])

    create table(:member_certifications) do
      add :member_id, references(:members, on_delete: :delete_all), null: false
      add :certification_id, references(:certifications, on_delete: :delete_all), null: false
      add :issued_on, :date
      add :expires_on, :date
      add :task_book_key, :string
      add :task_book_filename, :string
      add :task_book_content_type, :string
      add :certificate_key, :string
      add :certificate_filename, :string
      add :certificate_content_type, :string
      add :verified, :boolean, null: false, default: false
      add :notes, :text

      timestamps(type: :utc_datetime)
    end

    create unique_index(:member_certifications, [:member_id, :certification_id])

    # ## Assets

    create table(:assets) do
      add :public_id, :char, size: 6, null: false
      add :name, :string, null: false
      add :description, :text
      add :image_key, :string
      add :image_filename, :string
      add :image_content_type, :string
      add :active, :boolean, null: false, default: true

      timestamps(type: :utc_datetime)
    end

    create unique_index(:assets, [:public_id])

    # ## Operations

    create table(:operations) do
      add :title, :string, null: false
      add :description, :text
      add :starts_at, :utc_datetime, null: false
      add :ends_at, :utc_datetime, null: false
      add :visibility, :string, null: false, default: "members"
      add :created_by_id, references(:users, on_delete: :nothing), null: false

      timestamps(type: :utc_datetime)
    end

    create constraint(:operations, :ends_at_after_starts_at, check: "ends_at > starts_at")
    create index(:operations, [:starts_at])
    create index(:operations, [:visibility])

    create table(:operation_locations) do
      add :operation_id, references(:operations, on_delete: :delete_all), null: false
      add :name, :string, null: false
      add :point, :"geography(Point,4326)", null: false
      add :geofence_radius_m, :integer, null: false, default: 500
      add :notes, :text
      add :position, :integer, null: false, default: 0

      timestamps(type: :utc_datetime)
    end

    create index(:operation_locations, [:operation_id])
    create index(:operation_locations, [:point], using: :gist)
    create unique_index(:operation_locations, [:operation_id, :name])

    # ## Sightings

    create table(:sightings) do
      # Identity and visit (update point 0, HTTP mount)
      add :asset_id, references(:assets, on_delete: :delete_all), null: false
      add :session_token, :string, null: false
      add :visited_at, :utc_datetime_usec, null: false
      add :remote_ip, :inet
      add :user_agent, :text
      add :sec_ch_ua, :string
      add :sec_ch_ua_platform, :string
      add :sec_ch_ua_mobile, :string
      add :accept_language, :string
      add :referer, :text
      # The account that scanned the code (the sighting page requires login);
      # deleting the account keeps its sightings.
      add :user_id, references(:users, on_delete: :nilify_all)

      # Client environment (update point 1, socket connect)
      add :connected_at, :utc_datetime_usec
      add :timezone, :string
      add :screen_w, :integer
      add :screen_h, :integer
      add :device_pixel_ratio, :float
      add :languages, {:array, :string}
      add :connection_type, :string
      add :touch, :boolean

      # Geolocation (update point 1, after permission)
      add :located_at, :utc_datetime_usec
      add :point, :"geography(Point,4326)"
      add :accuracy, :float
      add :altitude, :float
      add :heading, :float
      add :speed, :float
      add :geo_denied, :boolean, null: false, default: false

      # Submission (update point 2, form submit)
      add :submitted_at, :utc_datetime_usec
      add :call_sign, :citext
      add :member_id, references(:members, on_delete: :nilify_all)
      add :claimed_responsibility, :boolean, null: false, default: false
      add :note, :text
      add :verified, :boolean, null: false, default: false
      add :operation_id, references(:operations, on_delete: :nilify_all)
      add :operation_location_id, references(:operation_locations, on_delete: :nilify_all)

      # Retention
      add :scrubbed_at, :utc_datetime_usec

      timestamps(type: :utc_datetime)
    end

    create index(:sightings, [:asset_id])
    create index(:sightings, [:member_id])
    create index(:sightings, [:operation_id])
    create index(:sightings, [:session_token])
    create index(:sightings, [:visited_at])
    create index(:sightings, [:point], using: :gist)
    create index(:sightings, [:user_id])

    create table(:operation_attachments) do
      add :operation_id, references(:operations, on_delete: :delete_all), null: false
      add :key, :string, null: false
      add :filename, :string, null: false
      add :content_type, :string, null: false
      add :description, :text, null: false
      add :uploaded_by_id, references(:users, on_delete: :nothing), null: false

      timestamps(type: :utc_datetime)
    end

    create index(:operation_attachments, [:operation_id])

    create constraint(:operation_attachments, :description_not_empty,
             check: "length(btrim(description)) > 0"
           )

    create table(:operation_attendance) do
      add :operation_id, references(:operations, on_delete: :delete_all), null: false
      add :member_id, references(:members, on_delete: :delete_all), null: false
      add :source, :string, null: false
      add :sighting_id, references(:sightings, on_delete: :nilify_all)
      add :recorded_at, :utc_datetime_usec, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:operation_attendance, [:operation_id, :member_id])

    # A member's intent to attend (SPEC.md §7.28, §9.12), kept apart from
    # operation_attendance, which records who actually showed up.
    create table(:operation_rsvps) do
      add :operation_id, references(:operations, on_delete: :delete_all), null: false
      add :member_id, references(:members, on_delete: :delete_all), null: false
      add :response, :string, null: false
      add :note, :string
      add :responded_at, :utc_datetime_usec, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:operation_rsvps, [:operation_id, :member_id])
    create index(:operation_rsvps, [:member_id])

    # GPX routes (SPEC.md §31). A route belongs to the attachment it was read
    # from and goes when that file is deleted.
    create table(:operation_routes) do
      add :operation_id, references(:operations, on_delete: :delete_all), null: false
      add :attachment_id, references(:operation_attachments, on_delete: :delete_all), null: false
      add :name, :string, null: false
      add :position, :integer, null: false, default: 0
      add :path, :"geography(MultiLineString,4326)", null: false
      add :length_m, :float, null: false, default: 0.0

      timestamps(type: :utc_datetime)
    end

    create index(:operation_routes, [:operation_id])
    create index(:operation_routes, [:attachment_id])

    # Planned tactical call signs (SPEC.md §7.31, §33).
    create table(:operation_tactical_call_signs) do
      add :operation_id, references(:operations, on_delete: :delete_all), null: false
      add :member_id, references(:members, on_delete: :delete_all), null: false
      add :tactical_call_sign, :citext, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:operation_tactical_call_signs, [:operation_id, :member_id])

    create unique_index(:operation_tactical_call_signs, [:operation_id, :tactical_call_sign],
             name: :operation_tactical_call_signs_sign_index
           )

    create index(:operation_tactical_call_signs, [:member_id])

    # ## Default locations

    create table(:default_locations) do
      add :name, :citext, null: false
      add :point, :"geography(Point,4326)", null: false
      add :position, :integer, null: false, default: 0

      timestamps(type: :utc_datetime)
    end

    create unique_index(:default_locations, [:name])

    # ## Nets

    create table(:net_sessions) do
      add :started_by_member_id, references(:members, on_delete: :nothing), null: false
      add :net_control_member_id, references(:members, on_delete: :nilify_all)
      add :operation_id, references(:operations, on_delete: :nilify_all)
      add :name, :string
      # Stations beaconing this word in an APRS position comment are checked in.
      add :aprs_keyword, :citext, null: false
      add :started_at, :utc_datetime, null: false
      add :ended_at, :utc_datetime
      add :notes, :text

      timestamps(type: :utc_datetime)
    end

    create index(:net_sessions, [:started_at])
    create index(:net_sessions, [:operation_id])
    # One keyword per active net so an APRS packet routes unambiguously.
    create unique_index(:net_sessions, [:aprs_keyword],
             name: :net_sessions_active_aprs_keyword_index,
             where: "ended_at IS NULL"
           )

    create table(:net_checkins) do
      add :net_session_id, references(:net_sessions, on_delete: :delete_all), null: false
      add :call_sign, :citext, null: false
      # Full APRS station id ("K4GWA-4") of the last position report that
      # placed this check-in; non-null marks the station as APRS-tracked.
      add :aprs_call_sign, :citext
      # Tactical call sign used in this net (SPEC.md §7.17, §33); only ever
      # looked up within one net, which net_session_id already narrows.
      add :tactical_call_sign, :citext
      add :member_id, references(:members, on_delete: :nilify_all)
      add :location_name, :string
      add :location_point, :"geography(Point,4326)"
      add :notes, :text
      add :recorded_at, :utc_datetime_usec, null: false
      add :ended_at, :utc_datetime_usec
      # Makes MCP check-ins idempotent (SPEC.md §7.17, §28).
      add :idempotency_key, :string

      timestamps(type: :utc_datetime)
    end

    create index(:net_checkins, [:net_session_id])
    create index(:net_checkins, [:member_id])
    # The open-check-in lookup made for every APRS position report.
    create index(:net_checkins, [:net_session_id, :call_sign], where: "ended_at IS NULL")

    create unique_index(:net_checkins, [:net_session_id, :idempotency_key],
             name: :net_checkins_idempotency_key_index,
             where: "idempotency_key IS NOT NULL"
           )

    # ## Documents

    create table(:documents) do
      add :title, :string, null: false
      add :key, :string, null: false
      add :filename, :string, null: false
      add :content_type, :string, null: false
      add :members_only, :boolean, null: false, default: true
      add :active, :boolean, null: false, default: true
      add :position, :integer, null: false, default: 0

      timestamps(type: :utc_datetime)
    end
  end
end
