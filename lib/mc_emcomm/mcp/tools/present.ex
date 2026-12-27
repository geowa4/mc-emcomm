defmodule McEmcomm.MCP.Tools.Present do
  @moduledoc """
  Serializers from context structs to the `structuredContent` maps described
  by `McEmcomm.MCP.Schemas`. Member PII beyond what the web UI shows the
  same tier never appears here: the member-tier views omit addresses,
  coordinates, and emergency contacts, and sightings use the member
  projection only (`McEmcomm.Sightings.list_for_asset_member_view/1`).
  """

  alias McEmcomm.Assets.Asset
  alias McEmcomm.Content.Document
  alias McEmcomm.Locations.DefaultLocation
  alias McEmcomm.Members.Member
  alias McEmcomm.Members.Position
  alias McEmcomm.Net.NetCheckin
  alias McEmcomm.Net.NetSession
  alias McEmcomm.Operations
  alias McEmcomm.Operations.Operation
  alias McEmcomm.Operations.OperationAttachment
  alias McEmcomm.Operations.OperationAttendance
  alias McEmcomm.Operations.OperationLocation
  alias McEmcomm.Operations.OperationRoute
  alias McEmcomm.Operations.OperationRsvp
  alias McEmcomm.Operations.OperationTacticalCallSign

  def datetime(nil), do: nil
  def datetime(%DateTime{} = dt), do: DateTime.to_iso8601(dt)

  def date(nil), do: nil
  def date(%Date{} = d), do: Date.to_iso8601(d)

  def point(%Geo.Point{coordinates: {lng, lat}}), do: %{"lat" => lat, "lng" => lng}
  def point(_point), do: nil

  def net(%NetSession{} = net) do
    %{
      "id" => net.id,
      "name" => net.name,
      "aprs_keyword" => net.aprs_keyword,
      "started_at" => datetime(net.started_at),
      "ended_at" => datetime(net.ended_at),
      "operation_id" => net.operation_id,
      "net_control_member_id" => net.net_control_member_id,
      "notes" => net.notes,
      "on_air" => is_nil(net.ended_at)
    }
  end

  def checkin(%NetCheckin{} = checkin) do
    %{
      "id" => checkin.id,
      "net_id" => checkin.net_session_id,
      "call_sign" => checkin.call_sign,
      "tactical_call_sign" => checkin.tactical_call_sign,
      "member_id" => checkin.member_id,
      "member_name" => member_name(checkin.member),
      "location_name" => checkin.location_name,
      "location" => point(checkin.location_point),
      "notes" => checkin.notes,
      "recorded_at" => datetime(checkin.recorded_at),
      "ended_at" => datetime(checkin.ended_at),
      "aprs_station" => checkin.aprs_call_sign
    }
  end

  @doc "A station ranked by `McEmcomm.Net.nearest_stations/3`."
  def nearest_station(%{checkin: %NetCheckin{} = checkin, distance_m: distance_m}) do
    checkin |> checkin() |> Map.merge(distances(distance_m))
  end

  @doc """
  A member ranked by `McEmcomm.Members.nearest_members/2`, with the name the
  operation plans for them (`%{member_id => tactical call sign}`), if any.
  """
  def nearest_member(%{member: %Member{} = member, distance_m: distance_m}, tactical_call_signs) do
    Map.merge(distances(distance_m), %{
      "id" => member.id,
      "name" => member.name,
      "call_sign" => member.call_sign,
      "tactical_call_sign" => tactical_call_signs[member.id]
    })
  end

  defp distances(distance_m) do
    %{
      "distance_m" => Float.round(distance_m / 1, 1),
      "distance_mi" => Float.round(distance_m / 1609.344, 1)
    }
  end

  defp member_name(%Member{name: name}), do: name
  defp member_name(_member), do: nil

  def operation_summary(%Operation{} = op) do
    %{
      "id" => op.id,
      "title" => op.title,
      "description" => op.description,
      "starts_at" => datetime(op.starts_at),
      "ends_at" => datetime(op.ends_at),
      "visibility" => Atom.to_string(op.visibility)
    }
  end

  def operation(%Operation{} = op) do
    op
    |> operation_summary()
    |> Map.merge(%{
      "locations" => Enum.map(op.locations, &operation_location/1),
      "attachments" => Enum.map(op.attachments, &operation_attachment/1),
      "rsvps" => op.rsvps |> Operations.sort_rsvps() |> Enum.map(&rsvp/1),
      "attendance" => Enum.map(op.attendance, &attendance/1),
      "tactical_call_signs" => Enum.map(op.tactical_call_signs, &tactical_assignment/1)
    })
  end

  def tactical_assignment(%OperationTacticalCallSign{member: %Member{} = member} = assignment) do
    %{
      "member_id" => member.id,
      "member_name" => member.name,
      "call_sign" => member.call_sign,
      "tactical_call_sign" => assignment.tactical_call_sign
    }
  end

  def operation_location(%OperationLocation{} = location) do
    %{
      "id" => location.id,
      "name" => location.name,
      "location" => point(location.point),
      "geofence_radius_m" => location.geofence_radius_m,
      "notes" => location.notes,
      "position" => location.position
    }
  end

  def operation_attachment(%OperationAttachment{} = attachment) do
    %{
      "id" => attachment.id,
      "filename" => attachment.filename,
      "content_type" => attachment.content_type,
      "description" => attachment.description
    }
  end

  @doc "A GPX route (§31) with the attachment it was read from; the line itself is not sent."
  def operation_route(%OperationRoute{} = route, %OperationAttachment{} = attachment) do
    %{
      "id" => route.id,
      "name" => route.name,
      "length_m" => route.length_m,
      "position" => route.position,
      "attachment" => operation_attachment(attachment)
    }
  end

  @doc "A GPX waypoint (§31) and whether the operation already has a location of that name."
  def waypoint(waypoint, already_added) do
    %{
      "name" => waypoint.name,
      "location" => point(waypoint.point),
      "description" => waypoint.description,
      "already_added" => already_added
    }
  end

  def rsvp(%OperationRsvp{member: %Member{} = member} = rsvp) do
    %{
      "member_id" => member.id,
      "member_name" => member.name,
      "call_sign" => member.call_sign,
      "response" => Atom.to_string(rsvp.response),
      "note" => rsvp.note,
      "responded_at" => datetime(rsvp.responded_at)
    }
  end

  def attendance(%OperationAttendance{member: %Member{} = member} = attendance) do
    %{
      "member_id" => member.id,
      "member_name" => member.name,
      "call_sign" => member.call_sign,
      "source" => Atom.to_string(attendance.source),
      "recorded_at" => datetime(attendance.recorded_at)
    }
  end

  def member_summary(%Member{} = member) do
    %{
      "id" => member.id,
      "user_id" => member.user_id,
      "name" => member.name,
      "call_sign" => member.call_sign,
      "status" => Atom.to_string(member.status),
      "license_class" => member.license_class && Atom.to_string(member.license_class),
      "positions" => positions(member),
      "inserted_at" => datetime(member.inserted_at)
    }
  end

  @doc """
  A member as the directory shows them (`Members.list_directory/1`): what
  approved members may know about one another, and nothing else.
  """
  def directory_member(%Member{} = member) do
    %{
      "id" => member.id,
      "name" => member.name,
      "call_sign" => member.call_sign,
      "email" => member.user.email,
      "license_class" => member.license_class && Atom.to_string(member.license_class),
      "positions" => positions(member),
      "home_location" => point(member.qth_point),
      "status" => Atom.to_string(member.status)
    }
  end

  @doc "The administrator's view of a member: everything on `/admin/members`."
  def member(%Member{} = member, audit) do
    member
    |> member_summary()
    |> Map.merge(%{
      "qth_address" => member.qth_address,
      "qth" => point(member.qth_point),
      "emergency_contact" => emergency_contact(member),
      "audit" =>
        Enum.map(audit, fn entry ->
          %{
            "from_status" => entry.from_status,
            "to_status" => entry.to_status,
            "reason" => entry.reason,
            "at" => datetime(entry.inserted_at)
          }
        end)
    })
  end

  def emergency_contact(%Member{emergency_contact_name: nil, emergency_contact_phone: nil}),
    do: nil

  def emergency_contact(%Member{} = member) do
    %{
      "name" => member.emergency_contact_name,
      "phone" => member.emergency_contact_phone,
      "relation" => member.emergency_contact_relation
    }
  end

  defp positions(%Member{positions: positions}) when is_list(positions),
    do: Enum.map(positions, & &1.name)

  defp positions(_member), do: []

  def asset(%Asset{} = asset) do
    %{
      "id" => asset.id,
      "public_id" => asset.public_id,
      "name" => asset.name,
      "description" => asset.description,
      "active" => asset.active,
      "sighting_url" =>
        Application.fetch_env!(:mc_emcomm, :qr_base_url) <> "/a/#{asset.public_id}/s"
    }
  end

  @doc "A sighting from the member projection (no telemetry columns exist on it)."
  def sighting(sighting) do
    %{
      "id" => sighting.id,
      "submitted_at" => datetime(sighting.submitted_at),
      "email" => sighting.email,
      "call_sign" => sighting.call_sign,
      "note" => sighting.note,
      "claimed_responsibility" => sighting.claimed_responsibility,
      "verified" => sighting.verified,
      "operation_id" => sighting.operation_id
    }
  end

  def leadership_position(%Position{members: members} = position) do
    %{
      "id" => position.id,
      "name" => position.name,
      "sort_order" => position.sort_order,
      "grants_admin" => position.grants_admin,
      "notify_on_new_member" => position.notify_on_new_member,
      "holder" => position_holder(members)
    }
  end

  defp position_holder([]), do: nil

  defp position_holder([%Member{} = member]),
    do: %{"member_id" => member.id, "name" => member.name, "call_sign" => member.call_sign}

  def catalog_item(kind, item) do
    %{
      "kind" => kind,
      "id" => item.id,
      "name" => item.name,
      "code" => item.code,
      "description" => item.description,
      "active" => item.active,
      "prerequisite_course_id" => Map.get(item, :prerequisite_course_id),
      "requires_task_book" => Map.get(item, :requires_task_book)
    }
  end

  def location(%DefaultLocation{} = location) do
    %{
      "id" => location.id,
      "name" => location.name,
      "location" => point(location.point),
      "position" => location.position
    }
  end

  def document(%Document{} = document) do
    %{
      "id" => document.id,
      "title" => document.title,
      "filename" => document.filename,
      "content_type" => document.content_type,
      "members_only" => document.members_only,
      "position" => document.position
    }
  end
end
