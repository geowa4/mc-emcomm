defmodule McEmcomm.Net.NetCheckin do
  use Ecto.Schema
  import Ecto.Changeset

  alias McEmcomm.TacticalCallSign

  @type t :: %__MODULE__{}

  schema "net_checkins" do
    field :call_sign, :string
    # The name the station goes by on this net instead of its call sign (§33).
    field :tactical_call_sign, :string
    # "K4GWA-4": set only from APRS position reports, never cast.
    field :aprs_call_sign, :string
    field :location_name, :string
    field :location_point, Geo.PostGIS.Geometry
    field :notes, :string
    field :recorded_at, :utc_datetime_usec
    field :ended_at, :utc_datetime_usec
    # Client-supplied retry key for MCP check-ins; unique per net (§7.17).
    field :idempotency_key, :string

    belongs_to :net_session, McEmcomm.Net.NetSession
    belongs_to :member, McEmcomm.Members.Member

    timestamps(type: :utc_datetime)
  end

  def changeset(checkin, attrs) do
    checkin
    |> cast(attrs, [
      :net_session_id,
      :call_sign,
      :tactical_call_sign,
      :member_id,
      :location_name,
      :location_point,
      :notes,
      :recorded_at,
      :idempotency_key
    ])
    |> validate_required([:net_session_id, :call_sign, :recorded_at])
    |> update_change(:call_sign, &String.upcase(String.trim(&1)))
    |> TacticalCallSign.validate()
    |> validate_length(:idempotency_key, min: 1, max: 128)
    |> foreign_key_constraint(:net_session_id)
    |> foreign_key_constraint(:member_id)
    |> unique_constraint(:idempotency_key,
      name: :net_checkins_idempotency_key_index,
      message: "was already used on this net"
    )
  end

  @doc """
  Corrections after entry; `member_id` is re-matched and the location snapshot
  is resolved programmatically in the context, never cast.
  """
  def update_changeset(checkin, attrs) do
    checkin
    |> cast(attrs, [:call_sign, :tactical_call_sign, :notes])
    |> validate_required([:call_sign])
    |> update_change(:call_sign, &String.upcase(String.trim(&1)))
    |> TacticalCallSign.validate()
    |> foreign_key_constraint(:member_id)
  end

  def end_changeset(checkin, ended_at) do
    change(checkin, ended_at: ended_at)
  end

  @doc """
  Moves the check-in to a position received over APRS-IS from `station`
  (the full call sign with SSID), marking it APRS-tracked.
  """
  def aprs_position_changeset(checkin, station, %Geo.Point{} = point) do
    change(checkin, aprs_call_sign: station, location_name: "APRS", location_point: point)
  end

  @doc """
  What to call the station: its tactical call sign when it has one (§33),
  otherwise its call sign.
  """
  @spec display_name(t()) :: String.t()
  def display_name(%__MODULE__{tactical_call_sign: tactical}) when is_binary(tactical),
    do: tactical

  def display_name(%__MODULE__{call_sign: call_sign}), do: call_sign

  @doc "Seconds on the net, or `nil` while the check-in is still active."
  def duration_seconds(%__MODULE__{ended_at: nil}), do: nil

  def duration_seconds(%__MODULE__{recorded_at: recorded_at, ended_at: ended_at}) do
    DateTime.diff(ended_at, recorded_at, :second)
  end
end
