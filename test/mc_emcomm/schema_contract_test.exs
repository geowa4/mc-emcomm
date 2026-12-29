defmodule McEmcomm.SchemaContractTest do
  @moduledoc """
  Facts about the database that a migration could change without any other
  test noticing.
  """
  use McEmcomm.DataCase, async: true

  # Deleting the parent is refused: these rows record who did something.
  @refuse ~w(membership_audit.actor_user_id net_sessions.started_by_member_id
             operation_attachments.uploaded_by_id operations.created_by_id)

  # Deleting the parent keeps the row and forgets the link.
  @forget ~w(certifications.prerequisite_course_id net_checkins.member_id
             net_sessions.net_control_member_id net_sessions.operation_id
             operation_attendance.sighting_id operation_radio_plan_channels.frequency_id
             sightings.member_id sightings.operation_id
             sightings.operation_location_id sightings.user_id users.merged_into_id)

  @searched_points ~w(members.qth_point operation_locations.point sightings.point)

  test "history outlives what it points at; everything else goes with its parent" do
    rules =
      Repo.query!("""
      SELECT c.conrelid::regclass::text || '.' || a.attname::text, c.confdeltype::text
      FROM pg_constraint c
      JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = c.conkey[1]
      WHERE c.contype = 'f'
      """).rows
      |> Enum.group_by(&List.last/1, &hd/1)
      |> Map.new(fn {rule, columns} -> {rule, Enum.sort(columns)} end)

    assert rules["a"] == Enum.sort(@refuse)
    assert rules["n"] == Enum.sort(@forget)
    assert rules |> Map.keys() |> Enum.sort() == ~w(a c n)
  end

  test "points that are searched by distance have a GiST index" do
    indexed =
      Repo.query!("SELECT tablename || '.' || indexdef FROM pg_indexes WHERE indexdef ~ 'gist'").rows
      |> List.flatten()

    for point <- @searched_points do
      [table, column] = String.split(point, ".")

      assert Enum.any?(indexed, &(&1 =~ ~r/^#{table}\..*\(#{column}\)/)),
             "#{point} needs a GiST index"
    end
  end

  test "every stored credential is redacted from inspect and logs" do
    {:ok, modules} = :application.get_key(:mc_emcomm, :modules)

    exposed =
      for module <- modules,
          Code.ensure_loaded?(module) and function_exported?(module, :__schema__, 1),
          field <- module.__schema__(:fields) -- module.__schema__(:redact_fields),
          Atom.to_string(field) =~ ~r/^hashed_|_secret$|(^|_)token$|password/,
          do: {module, field}

    assert exposed == [], "add `redact: true`"
  end
end
