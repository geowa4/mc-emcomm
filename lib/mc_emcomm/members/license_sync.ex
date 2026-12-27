defmodule McEmcomm.Members.LicenseSync do
  @moduledoc """
  Brings a member's profile in line with license records (§34), in two steps:
  `propose/2` looks the member's saved call sign up and says what would
  change, and `accept/2` saves the changes a person chose. Nothing is stored
  in between.

  Only approved members can be synced. A match does not show that whoever
  typed a call sign holds it, so someone still waiting for approval must not
  be handed the licensee's address.
  """

  import Ecto.Query, warn: false

  alias McEmcomm.Accounts.User
  alias McEmcomm.Callsigns
  alias McEmcomm.Callsigns.License
  alias McEmcomm.MCP.RateLimiter
  alias McEmcomm.Members
  alias McEmcomm.Members.Member
  alias McEmcomm.Repo

  # Each lookup calls a third party (§34).
  @lookups_per_minute 10

  @fields [:name, :license_class, :qth_address, :qth_point]

  @enforce_keys [:member_id, :call_sign, :license, :changes]
  defstruct [:member_id, :call_sign, :license, :changes]

  @type field :: :name | :license_class | :qth_address | :qth_point
  @type change :: %{field: field(), from: term(), to: term()}
  @type t :: %__MODULE__{
          member_id: integer(),
          call_sign: String.t(),
          license: License.t(),
          changes: [change()]
        }
  @type reason ::
          :not_approved
          | :no_call_sign
          | :not_found
          | :unavailable
          | :stale
          | :nothing_chosen
          | {:rate_limited, pos_integer()}

  @doc "The profile fields a sync can change."
  @spec fields() :: [field()]
  def fields, do: @fields

  @doc """
  Looks up the member's saved call sign on behalf of `user`, whose lookups are
  limited to #{@lookups_per_minute} a minute. `changes` is empty when the
  profile already matches and for a club's license, which describes no person.
  """
  @spec propose(integer(), User.t()) :: {:ok, t()} | {:error, reason()}
  def propose(member_id, %User{} = user) do
    with {:ok, member} <- approved(Repo.get(Member, member_id)),
         {:ok, call_sign} <- call_sign(member),
         :ok <- check_limit(user) do
      case Callsigns.lookup(call_sign) do
        {:ok, license} -> {:ok, build(member, call_sign, license)}
        :invalid -> {:error, :no_call_sign}
        reason -> {:error, reason}
      end
    end
  end

  @doc """
  Saves the chosen `fields` of a proposal. Refuses with `:stale`, saving
  nothing, when the profile has changed so that the proposal would now read
  differently.
  """
  @spec accept(t(), [field()]) :: {:ok, Member.t()} | {:error, reason() | Ecto.Changeset.t()}
  def accept(%__MODULE__{} = proposal, fields) do
    case for %{field: field, to: to} <- proposal.changes, field in fields, do: {field, to} do
      [] -> {:error, :nothing_chosen}
      chosen -> save(proposal, Map.new(chosen))
    end
  end

  defp save(proposal, attrs) do
    Repo.transaction(fn ->
      member =
        Member |> where([m], m.id == ^proposal.member_id) |> lock("FOR UPDATE") |> Repo.one()

      with {:ok, member} <- approved(member),
           :ok <- check_current(proposal, member),
           {:ok, member} <- Members.update_profile(member, attrs) do
        member
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  @doc """
  Names a proposal by what it says, so that a caller who holds only the id
  (the MCP connector, which remembers nothing between requests) can accept
  exactly what was shown.
  """
  @spec proposal_id(t()) :: String.t()
  def proposal_id(%__MODULE__{} = proposal) do
    changes =
      for change <- proposal.changes, do: {change.field, plain(change.from), plain(change.to)}

    :sha256
    |> :crypto.hash(:erlang.term_to_binary({proposal.member_id, proposal.call_sign, changes}))
    |> binary_part(0, 12)
    |> Base.encode16(case: :lower)
  end

  defp plain(%Geo.Point{coordinates: coordinates}), do: coordinates
  defp plain(value), do: value

  @doc "One sentence for a person about why there is nothing to accept."
  @spec message(reason() | Ecto.Changeset.t()) :: String.t()
  def message(:not_approved), do: "Only an approved member's profile can be synced."
  def message(:no_call_sign), do: "The profile has no call sign to look up. Save one first."
  def message(:not_found), do: "The call sign isn't in license records. Check it for a typo."
  def message(:unavailable), do: "Couldn't check license records right now. Try again later."
  def message(:stale), do: "The proposed changes are out of date. Nothing was saved; sync again."
  def message(:nothing_chosen), do: "Choose at least one of the proposed changes."

  def message({:rate_limited, seconds}),
    do: "Too many lookups. Try again in #{seconds} seconds."

  def message(%Ecto.Changeset{}),
    do: "The changes couldn't be saved. Check the rest of the profile first."

  defp approved(%Member{status: :approved} = member), do: {:ok, member}
  defp approved(_member), do: {:error, :not_approved}

  defp call_sign(member) do
    case Callsigns.normalize(member.call_sign) do
      nil -> {:error, :no_call_sign}
      call_sign -> {:ok, call_sign}
    end
  end

  defp check_limit(user) do
    with {:error, seconds} <- RateLimiter.check({:callsign_lookup, user.id}, @lookups_per_minute),
         do: {:error, {:rate_limited, seconds}}
  end

  defp check_current(proposal, member) do
    if build(member, Callsigns.normalize(member.call_sign), proposal.license) == proposal,
      do: :ok,
      else: {:error, :stale}
  end

  defp build(member, call_sign, license) do
    %__MODULE__{
      member_id: member.id,
      call_sign: call_sign,
      license: license,
      changes: changes(member, license)
    }
  end

  defp changes(member, %License{kind: :person} = license) do
    for {field, to} <- [
          name: license.name,
          license_class: license.license_class,
          qth_address: license.address,
          qth_point: license.point
        ],
        to != nil and comparable(Map.fetch!(member, field)) != comparable(to),
        do: %{field: field, from: Map.fetch!(member, field), to: to}
  end

  defp changes(_member, _club), do: []

  # Records are in capitals, and an estimated point is no finer than the four
  # decimals the directory shows.
  defp comparable(text) when is_binary(text),
    do: text |> String.split() |> Enum.join(" ") |> String.downcase()

  defp comparable(%Geo.Point{coordinates: {lng, lat}}),
    do: {Float.round(lng / 1, 4), Float.round(lat / 1, 4)}

  defp comparable(value), do: value
end
