defmodule McEmcomm.CallsignsTest do
  # Every call sign here is its own: `identify/1` caches across tests.
  use ExUnit.Case, async: true

  import McEmcomm.CallsignFixtures
  import Mox

  alias McEmcomm.CallsignMock
  alias McEmcomm.Callsigns
  alias McEmcomm.Callsigns.Cache
  alias McEmcomm.Callsigns.License

  setup :verify_on_exit!

  describe "normalize/1" do
    test "trims, upcases, and drops portable designators and SSIDs" do
      for input <- [" w9aaa ", "W9AAA/P", "w9aaa/qrp", "VE3/W9AAA", "W9AAA-7", "W9AAA/7"] do
        assert Callsigns.normalize(input) == "W9AAA", input
      end
    end

    test "is nil for what is not shaped like a call sign" do
      for input <- ["", "SAG1", "Rest Stop 2", "W9", "W9AAA?x=1", "../W", <<255>>, nil] do
        assert Callsigns.normalize(input) == nil, inspect(input)
      end
    end
  end

  test "us?/1 tells FCC call signs from the rest" do
    assert Enum.all?(~w(W9AAA KD2ABC N1MM AA1A AL7X), &Callsigns.us?/1)
    refute Enum.any?(~w(VE3XYZ 2E0ABC G4ABC AM1A), &Callsigns.us?/1)
  end

  describe "lookup/1" do
    test "answers a US call sign from callook.info alone" do
      expect(CallsignMock, :fetch, fn :callook, "W9AAB" -> {:ok, callook_person()} end)

      assert {:ok, license} = Callsigns.lookup("w9aab/p")

      assert %License{
               call_sign: "W9AAB",
               kind: :person,
               source: :callook,
               name: "Jordan Q McSample",
               license_class: :amateur_extra,
               expires_on: ~D[2033-09-09],
               address: "1 EXAMPLE ST, ROCHESTER, NY 14604"
             } = license

      assert license.point.coordinates == {-77.61, 43.16}
    end

    test "trusts callook.info's INVALID without asking HamDB" do
      expect(CallsignMock, :fetch, fn :callook, _ -> {:ok, %{"status" => "INVALID"}} end)

      assert Callsigns.lookup("W9AAC") == :not_found
    end

    test "asks HamDB when callook.info cannot answer" do
      for answer <- [{:ok, %{"status" => "UPDATING"}}, {:error, :unreachable}] do
        expect(CallsignMock, :fetch, fn :callook, _ -> answer end)
        expect(CallsignMock, :fetch, fn :hamdb, "W9AAD" -> {:ok, hamdb_person()} end)

        assert {:ok, %License{source: :hamdb, name: "Jordan Q Sample"} = license} =
                 Callsigns.lookup("W9AAD")

        assert license.license_class == :general
        assert license.address == "1 EXAMPLE ST, ROCHESTER, NY 14604"
      end
    end

    test "HamDB standing in does not get to say that a US call sign does not exist" do
      expect(CallsignMock, :fetch, fn :callook, _ -> {:error, :unreachable} end)
      expect(CallsignMock, :fetch, fn :hamdb, _ -> {:ok, hamdb_not_found()} end)

      assert Callsigns.lookup("W9AAE") == :unavailable
    end

    test "is :unavailable when neither service makes sense" do
      expect(CallsignMock, :fetch, 2, fn _, _ -> {:ok, %{"surprise" => true}} end)

      assert Callsigns.lookup("W9AAF") == :unavailable
    end

    test "asks HamDB directly about other countries, and believes it" do
      expect(CallsignMock, :fetch, fn :hamdb, "VE3AAA" ->
        {:ok, hamdb_person(%{"class" => "", "country" => "Canada", "state" => "ON"})}
      end)

      assert {:ok, %License{license_class: nil, address: address}} = Callsigns.lookup("VE3AAA")
      assert address == "1 EXAMPLE ST, ROCHESTER, ON 14604, Canada"

      expect(CallsignMock, :fetch, fn :hamdb, "VE3AAB" -> {:ok, hamdb_not_found()} end)
      assert Callsigns.lookup("VE3AAB") == :not_found
    end

    test "does not ask about what is not a call sign" do
      assert Callsigns.lookup("SAG1") == :invalid
    end

    test "reads a club, which has no class and keeps its name as listed" do
      expect(CallsignMock, :fetch, fn :callook, _ -> {:ok, callook_club()} end)

      assert {:ok, %License{kind: :club, name: "EXAMPLE RADIO CLUB", license_class: nil}} =
               Callsigns.lookup("W9AAG")
    end

    test "survives a record with fields missing or of the wrong type" do
      expect(CallsignMock, :fetch, fn :callook, _ ->
        {:ok,
         %{
           "status" => "VALID",
           "type" => "PERSON",
           "current" => "nonsense",
           "address" => nil,
           "location" => %{"latitude" => "north", "longitude" => 3},
           "otherInfo" => %{"expiryDate" => "13/45/2030"}
         }}
      end)

      assert {:ok, %License{name: nil, address: nil, point: nil, expires_on: nil}} =
               Callsigns.lookup("W9AAH")
    end
  end

  test "person_name/1 turns a surname-first name around" do
    assert License.person_name("SAMPLE, JORDAN Q") == "Jordan Q Sample"
    assert License.person_name("JORDAN O'SAMPLE III") == "Jordan O'Sample III"
    assert License.person_name("Jordan de la Sample") == "Jordan de la Sample"
  end

  test "expired?/2 allows the expiration date itself" do
    license = %License{call_sign: "W9AAA", kind: :person, source: :callook}

    refute License.expired?(license, ~D[2030-01-01])
    refute License.expired?(%{license | expires_on: ~D[2030-01-01]}, ~D[2030-01-01])
    assert License.expired?(%{license | expires_on: ~D[2030-01-01]}, ~D[2030-01-02])
  end

  describe "identify/1" do
    test "asks once, and never carries an address or coordinates" do
      expect(CallsignMock, :fetch, fn :callook, "W9AAI" -> {:ok, callook_person()} end)

      for input <- ["W9AAI", "w9aai/m"] do
        assert {:ok, %License{name: "Jordan Q McSample", address: nil, point: nil}} =
                 Callsigns.identify(input)
      end
    end

    test "asks again after failing to check" do
      expect(CallsignMock, :fetch, 4, fn _, _ -> {:error, :unreachable} end)

      assert Callsigns.identify("W9AAJ") == :unavailable
      assert Callsigns.identify("W9AAJ") == :unavailable
    end

    test "forgets an entry once its time is up" do
      Cache.put("W9AAK", :not_found, 1_000, 0)

      assert Cache.fetch("W9AAK", 999) == {:ok, :not_found}
      assert Cache.fetch("W9AAK", 1_000) == :error
    end
  end
end
