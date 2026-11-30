defmodule McEmcomm.GpxTest do
  use ExUnit.Case, async: true

  alias McEmcomm.Gpx

  @fixtures Path.expand("../support/fixtures/gpx", __DIR__)

  defp fixture(name), do: File.read!(Path.join(@fixtures, name))

  describe "parse/1" do
    test "reads a recorded ride as one route" do
      assert {:ok, %Gpx{routes: [route], waypoints: []}} =
               Gpx.parse(fixture("rochester_road_cycling.gpx"))

      assert route.name == "Rochester Road Cycling"
      assert [segment] = route.segments
      assert length(segment) > 100
      assert hd(segment) == {-77.580254, 43.154644}
    end

    test "reads routes, tracks, and waypoints, skipping what it cannot use" do
      assert {:ok, %Gpx{routes: routes, waypoints: waypoints}} =
               Gpx.parse(fixture("charity_ride.gpx"))

      # A rte is one line; route-point names are not the route's name.
      assert [loop_25, loop_50, unnamed] = routes
      assert loop_25.name == "25 Mile Loop"
      assert [[{-77.602, 43.258}, _, _, {-77.602, 43.258}]] = loop_25.segments

      # Track segments stay separate; the unparseable point and the
      # one-point segment are dropped; extension text is not the name.
      assert loop_50.name == "50 Mile Loop"
      assert [[_, _, _], [{-77.95, 43.31}, {-78.05, 43.33}]] = loop_50.segments

      assert unnamed.name == nil

      # The out-of-range waypoint is dropped; a blank name becomes nil.
      assert [start, rest_stop, blank] = waypoints
      assert start.name == "Start / Finish"
      assert start.description == "Registration tent & net control"
      assert start.point == %Geo.Point{coordinates: {-77.602, 43.258}, srid: 4326}
      assert rest_stop.description == nil
      assert blank.name == nil
    end

    test "accepts prefixed elements and a byte-order mark" do
      xml = """
      ﻿<gpx:gpx xmlns:gpx="http://www.topografix.com/GPX/1/1">
        <gpx:trk><gpx:name>Prefixed</gpx:name><gpx:desc>ignored</gpx:desc><gpx:trkseg>
          <gpx:trkpt lat="43.1" lon="-77.6"/><gpx:trkpt lat="43.2" lon="-77.7"/>
        </gpx:trkseg></gpx:trk>
      </gpx:gpx>
      """

      assert {:ok, %Gpx{routes: [%{name: "Prefixed", segments: [[_, _]]}]}} = Gpx.parse(xml)
    end

    test "a valid file with nothing usable is empty" do
      assert Gpx.parse("<gpx><metadata><name>Nothing</name></metadata></gpx>") ==
               {:ok, %Gpx{routes: [], waypoints: []}}
    end

    test "rejects other XML, broken XML, and non-XML" do
      assert Gpx.parse("<kml><Placemark/></kml>") == {:error, :invalid_gpx}
      assert Gpx.parse("<gpx><trk>") == {:error, :invalid_gpx}
      assert Gpx.parse("not xml at all") == {:error, :invalid_gpx}
      assert Gpx.parse(<<0xFF, 0xFE, 0x00>>) == {:error, :invalid_gpx}
    end

    test "does not expand entities declared in a DTD" do
      xml = """
      <?xml version="1.0"?>
      <!DOCTYPE gpx [<!ENTITY xxe SYSTEM "file:///etc/passwd">]>
      <gpx><wpt lat="43.1" lon="-77.6"><name>&xxe;</name></wpt></gpx>
      """

      case Gpx.parse(xml) do
        {:ok, %Gpx{waypoints: [%{name: name}]}} -> assert name == "&xxe;"
        {:error, :invalid_gpx} -> :ok
      end
    end
  end

  test "gpx_filename?/1 goes by extension, any case" do
    assert Gpx.gpx_filename?("ride.gpx")
    assert Gpx.gpx_filename?("RIDE.GPX")
    refute Gpx.gpx_filename?("ride.kml")
    refute Gpx.gpx_filename?("gpx")
    refute Gpx.gpx_filename?(nil)
  end
end
