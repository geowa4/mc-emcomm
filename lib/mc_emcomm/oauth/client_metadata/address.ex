defmodule McEmcomm.OAuth.ClientMetadata.Address do
  @moduledoc """
  Which IP addresses the server may connect to on a client's say-so
  (SPEC.md §28): public unicast only, so that a metadata URL cannot reach the
  host itself, its private network, or a cloud metadata service.
  """
  import Bitwise

  @refused_v4 [
    {{0, 0, 0, 0}, 8},
    {{10, 0, 0, 0}, 8},
    {{100, 64, 0, 0}, 10},
    {{127, 0, 0, 0}, 8},
    {{169, 254, 0, 0}, 16},
    {{172, 16, 0, 0}, 12},
    {{192, 0, 0, 0}, 24},
    {{192, 0, 2, 0}, 24},
    {{192, 88, 99, 0}, 24},
    {{192, 168, 0, 0}, 16},
    {{198, 18, 0, 0}, 15},
    {{198, 51, 100, 0}, 24},
    {{203, 0, 113, 0}, 24},
    # Multicast, reserved, and broadcast.
    {{224, 0, 0, 0}, 3}
  ]

  @doc "Whether the address is a public unicast address."
  @spec public?(:inet.ip_address()) :: boolean()
  def public?({_, _, _, _} = address) do
    not Enum.any?(@refused_v4, fn {network, bits} ->
      to_integer(address) >>> (32 - bits) == to_integer(network) >>> (32 - bits)
    end)
  end

  # Only global unicast (2000::/3) is allowed, which leaves out loopback,
  # link-local, unique-local, multicast, IPv4-mapped, and NAT64. Within it:
  # protocol assignments and Teredo (2001::/23), documentation, and 6to4,
  # which embeds an IPv4 address.
  def public?({a, b, _, _, _, _, _, _}) do
    a in 0x2000..0x3FFF and
      not (a == 0x2001 and (b < 0x0200 or b == 0x0DB8)) and
      a != 0x2002 and
      not (a == 0x3FFF and b < 0x1000)
  end

  defp to_integer({a, b, c, d}), do: a <<< 24 ||| b <<< 16 ||| c <<< 8 ||| d
end
