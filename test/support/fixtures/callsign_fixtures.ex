defmodule McEmcomm.CallsignFixtures do
  @moduledoc "Answers shaped like callook.info's and HamDB's, about fictional licensees."

  def callook_person(overrides \\ %{}) do
    Map.merge(
      %{
        "status" => "VALID",
        "type" => "PERSON",
        "current" => %{"operClass" => "EXTRA"},
        "name" => "JORDAN Q MCSAMPLE",
        "address" => %{"line1" => "1 EXAMPLE ST", "line2" => "ROCHESTER, NY 14604"},
        "location" => %{"latitude" => "43.16", "longitude" => "-77.61"},
        "otherInfo" => %{"expiryDate" => "09/09/2033"}
      },
      overrides
    )
  end

  def callook_club do
    callook_person(%{
      "type" => "CLUB",
      "current" => %{"operClass" => ""},
      "name" => "EXAMPLE RADIO CLUB"
    })
  end

  def hamdb_person(overrides \\ %{}) do
    record =
      Map.merge(
        %{
          "class" => "G",
          "expires" => "09/09/2033",
          "status" => "A",
          "lat" => "43.16",
          "lon" => "-77.61",
          "fname" => "JORDAN",
          "mi" => "Q",
          "name" => "SAMPLE",
          "suffix" => "",
          "addr1" => "1 EXAMPLE ST",
          "addr2" => "ROCHESTER",
          "state" => "NY",
          "zip" => "14604",
          "country" => "United States"
        },
        overrides
      )

    %{"hamdb" => %{"callsign" => record, "messages" => %{"status" => "OK"}}}
  end

  def hamdb_not_found do
    %{
      "hamdb" => %{
        "callsign" => %{"call" => "NOT_FOUND"},
        "messages" => %{"status" => "NOT_FOUND"}
      }
    }
  end
end
