defmodule McEmcomm.MCP.Tools.LicenseSync do
  @moduledoc """
  What the license sync tools share (SPEC.md §28, §34). The connector keeps
  nothing between requests, so accepting looks the license up again and saves
  only if that gives the proposal whose id was shown: a caller chooses among
  the proposed values and never supplies one.
  """

  alias McEmcomm.Accounts.User
  alias McEmcomm.Callsigns.License
  alias McEmcomm.MCP.Schemas
  alias McEmcomm.MCP.Tools.Present
  alias McEmcomm.Members.LicenseSync
  alias McEmcomm.Members.Member

  @names %{
    name: "name",
    license_class: "license_class",
    qth_address: "qth_address",
    qth_point: "qth"
  }

  @doc "What every propose tool tells the model to do with its answer."
  def propose_guidance do
    "Saves nothing. Show the person each change, current value and proposed value, and " <>
      "let them choose before accepting. Say so if the license has expired. The qth change " <>
      "is only estimated from the mailing address and, once saved, every approved member " <>
      "can see it, so point that out. No changes means there is nothing to accept."
  end

  @doc "The arguments of an accept tool, beyond whose profile it is."
  def accept_properties do
    %{
      "proposal_id" => Schemas.string("proposal_id of the proposal that was shown.", max: 64),
      "fields" =>
        Map.put(
          Schemas.array(
            Schemas.string("A field from the proposal's changes.", enum: Map.values(@names)),
            "The changes the person agreed to; the rest are left alone."
          ),
          "minItems",
          1
        )
    }
  end

  def output_schema do
    value = %{
      "anyOf" => [%{"type" => "string"}, Schemas.point(), %{"type" => "null"}],
      "description" => "Text, a point for qth, or null when not set."
    }

    Schemas.object(
      %{
        "proposal_id" => Schemas.string("Pass to the accept tool with the chosen fields."),
        "member_id" => Schemas.id("Member id."),
        "call_sign" => Schemas.string("The call sign looked up."),
        "license" =>
          Schemas.object(
            %{
              "name" => Schemas.nullable_string("Licensee."),
              "kind" =>
                Schemas.string("A club's license has nothing to sync.", enum: ~w(person club)),
              "expires_on" => Schemas.nullable_date("Expiration date."),
              "expired" =>
                Schemas.boolean("Expired: operating is not allowed until it is renewed."),
              "source" =>
                Schemas.string("Where it was found; hamdb can be behind the FCC.",
                  enum: ~w(callook hamdb)
                )
            },
            ~w(name kind expires_on expired source)
          ),
        "changes" =>
          Schemas.array(
            Schemas.object(
              %{
                "field" => Schemas.string("Profile field.", enum: Map.values(@names)),
                "from" => value,
                "to" => value
              },
              ~w(field from to)
            ),
            "What would change; empty when the profile already matches."
          )
      },
      ~w(proposal_id member_id call_sign license changes)
    )
  end

  @spec propose(integer(), User.t()) :: {:ok, map()} | {:error, String.t()}
  def propose(member_id, user) do
    case LicenseSync.propose(member_id, user) do
      {:ok, proposal} -> {:ok, present(proposal)}
      {:error, reason} -> {:error, LicenseSync.message(reason)}
    end
  end

  @spec accept(integer(), map(), User.t()) ::
          {:ok, Member.t()} | {:error, String.t() | Ecto.Changeset.t()}
  def accept(member_id, args, user) do
    with {:ok, proposal} <- LicenseSync.propose(member_id, user),
         :ok <- check_shown(proposal, args["proposal_id"]),
         {:ok, fields} <- chosen(proposal, args["fields"]),
         {:ok, member} <- LicenseSync.accept(proposal, fields) do
      {:ok, member}
    else
      {:error, %Ecto.Changeset{} = changeset} -> {:error, changeset}
      {:error, message} when is_binary(message) -> {:error, message}
      {:error, reason} -> {:error, LicenseSync.message(reason)}
    end
  end

  defp check_shown(proposal, id) do
    if LicenseSync.proposal_id(proposal) == id, do: :ok, else: {:error, :stale}
  end

  defp chosen(proposal, names) do
    proposed = for %{field: field} <- proposal.changes, into: %{}, do: {@names[field], field}

    case Enum.reject(names, &is_map_key(proposed, &1)) do
      [] -> {:ok, Enum.map(names, &proposed[&1])}
      [name | _] -> {:error, "The proposal has no change to #{name}. Nothing was saved."}
    end
  end

  defp present(proposal) do
    license = proposal.license

    %{
      "proposal_id" => LicenseSync.proposal_id(proposal),
      "member_id" => proposal.member_id,
      "call_sign" => proposal.call_sign,
      "license" => %{
        "name" => license.name,
        "kind" => to_string(license.kind),
        "expires_on" => Present.date(license.expires_on),
        "expired" => License.expired?(license),
        "source" => to_string(license.source)
      },
      "changes" =>
        for change <- proposal.changes do
          %{
            "field" => @names[change.field],
            "from" => value(change.from),
            "to" => value(change.to)
          }
        end
    }
  end

  defp value(nil), do: nil
  defp value(%Geo.Point{} = point), do: Present.point(point)
  defp value(value), do: to_string(value)
end
