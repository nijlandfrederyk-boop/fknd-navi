import XCTest
@testable import TruckNavCore

final class FeedTests: XCTestCase {
    func testNDWClosureAndBridge() throws {
        let events = NDWParser.parse(xml: ndwXML, feed: "test")
        XCTAssertEqual(events.count, 2)
        let closure = try XCTUnwrap(events.first { $0.id == "NLRWS_1" })
        XCTAssertEqual(closure.kind, .closure)
        XCTAssertEqual(closure.title, "Afsluiting")
        XCTAssertEqual(closure.detail, "Wegwerkzaamheden")
        XCTAssertEqual(closure.line.count, 3)
        XCTAssertEqual(closure.pin.latitude, 52.371, accuracy: 0.0001)
        XCTAssertEqual(closure.pin.longitude, 4.891, accuracy: 0.0001)
        XCTAssertNotNil(closure.ends)

        let bridge = try XCTUnwrap(events.first { $0.id == "BRUG_1" })
        XCTAssertEqual(bridge.kind, .bridge)
        XCTAssertEqual(bridge.title, "Brugopening")
        XCTAssertEqual(bridge.pin.latitude, 52.4402, accuracy: 0.0001)
        XCTAssertEqual(bridge.pin.longitude, 4.8249, accuracy: 0.0001)
    }

    func testTrafficFilterUsesTimePlaceAndRoute() throws {
        let now = try XCTUnwrap(NDWDate.parse("2026-12-06T16:00:00Z"))
        let open = TrafficEvent(id: "a", kind: .closure, title: "Afsluiting", pin: Coordinate(latitude: 52.37, longitude: 4.89), ends: NDWDate.parse("2026-12-08T00:00:00Z"), feed: "actueel")
        let ended = TrafficEvent(id: "b", kind: .accident, title: "Ongeval", pin: Coordinate(latitude: 52.37, longitude: 4.90), ends: NDWDate.parse("2026-12-06T12:00:00Z"), feed: "srti")
        let far = TrafficEvent(id: "c", kind: .roadworks, title: "Werk", pin: Coordinate(latitude: 53.22, longitude: 6.57), feed: "actueel")
        let soonBridge = TrafficEvent(id: "d", kind: .bridge, title: "Brugopening", pin: Coordinate(latitude: 52.44, longitude: 4.82), starts: NDWDate.parse("2026-12-06T18:00:00Z"), ends: NDWDate.parse("2026-12-06T18:10:00Z"), feed: "bruggen")
        let laterBridge = TrafficEvent(id: "e", kind: .bridge, title: "Brugopening", pin: Coordinate(latitude: 52.44, longitude: 4.83), starts: NDWDate.parse("2026-12-20T18:00:00Z"), ends: NDWDate.parse("2026-12-20T18:10:00Z"), feed: "bruggen")
        let nearRoad = TrafficEvent(id: "f", kind: .obstruction, title: "Pech", pin: Coordinate(latitude: 52.50, longitude: 5.20), feed: "srti")

        let local = TrafficFilter.relevant([open, ended, far, soonBridge, laterBridge], user: nil, route: nil, now: now)
        XCTAssertEqual(Set(local.map(\.id)), ["a", "d"])

        let route = [
            Coordinate(latitude: 52.50, longitude: 5.20),
            Coordinate(latitude: 52.51, longitude: 5.21)
        ]
        let along = TrafficFilter.relevant([far, nearRoad, laterBridge], user: nil, route: route, now: now)
        XCTAssertEqual(along.map(\.id), ["f"])
    }

    func testOverpassCamerasAndCorridor() throws {
        let cameras = try OverpassCameras.parse(Data(overpass.utf8))
        XCTAssertEqual(cameras.count, 4)
        let fixed = try XCTUnwrap(cameras.first { $0.id == "node/10" })
        XCTAssertEqual(fixed.kind, .fixed)
        XCTAssertEqual(fixed.maxSpeedKmh, 100)
        XCTAssertEqual(fixed.directionDegrees ?? -1, 90, accuracy: 0.1)
        XCTAssertEqual(cameras.first { $0.id == "node/11" }?.kind, .redLight)
        XCTAssertEqual(cameras.first { $0.kind == .averageStart }?.maxSpeedKmh, 80)
        XCTAssertEqual(cameras.first { $0.kind == .averageEnd }?.coordinate.latitude ?? 0, 52.42, accuracy: 0.001)
        XCTAssertEqual(OverpassCameras.parseMaxspeed("50 mph"), 80)
        XCTAssertNil(OverpassCameras.parseMaxspeed("none"))
        XCTAssertEqual(OverpassCameras.parseDirection("NW"), 315)

        let start = Coordinate(latitude: 52, longitude: 4.8)
        var points: [Coordinate] = []
        var cumulative: [Double] = []
        for index in 0..<30 {
            let meters = Double(index) * 2000
            points.append(Coordinate(latitude: start.latitude + meters / 111_132, longitude: start.longitude))
            cumulative.append(meters)
        }
        let box = try XCTUnwrap(CameraCorridor.bbox(points: points, cumulative: cumulative, fromMeters: 0, lookaheadMeters: 20_000, padMeters: 2_000))
        XCTAssertLessThan(box.latSpan, 0.35)
        XCTAssertGreaterThan(box.north, 52)
        let query = OverpassCameras.query(box)
        XCTAssertTrue(query.contains("speed_camera"))
        XCTAssertTrue(query.contains("average_speed"))
        XCTAssertTrue(query.contains("traffic_signals"))
        XCTAssertFalse(query.contains("52,"))
        XCTAssertTrue(query.contains("."))
    }
}

private let ndwXML = """
<?xml version="1.0"?>
<mc:messageContainer>
<sit:situation id="NLRWS_1">
  <sit:overallSeverity>medium</sit:overallSeverity>
  <sit:situationRecord xsi:type="sit:RoadOrCarriagewayOrLaneManagement" id="NLRWS_1_1">
    <sit:cause>
      <sit:causeDescription><com:values><com:value lang="nl">Wegwerkzaamheden</com:value></com:values></sit:causeDescription>
      <sit:causeType>roadMaintenance</sit:causeType>
    </sit:cause>
    <sit:generalPublicComment><sit:comment><com:values><com:value lang="nl">Verkeer wordt omgeleid</com:value></com:values></sit:comment></sit:generalPublicComment>
    <com:overallStartTime>2026-12-06T08:00:00Z</com:overallStartTime>
    <com:overallEndTime>2026-12-08T18:00:00Z</com:overallEndTime>
    <loc:gmlLineString><loc:posList>52.37000 4.89000 52.37100 4.89100 52.37200 4.89200</loc:posList></loc:gmlLineString>
    <sit:roadOrCarriagewayOrLaneManagementType>carriagewayClosures</sit:roadOrCarriagewayOrLaneManagementType>
  </sit:situationRecord>
</sit:situation>
<sit:situation id="BRUG_1">
  <sit:situationRecord xsi:type="sit:GeneralNetworkManagement">
    <com:overallStartTime>2026-12-06T18:00:00.123Z</com:overallStartTime>
    <com:overallEndTime>2026-12-06T18:10:00Z</com:overallEndTime>
    <loc:pointCoordinates>
      <loc:latitude>52.4402</loc:latitude>
      <loc:longitude>4.8249</loc:longitude>
    </loc:pointCoordinates>
    <sit:generalNetworkManagementType>bridgeSwingInOperation</sit:generalNetworkManagementType>
  </sit:situationRecord>
</sit:situation>
</mc:messageContainer>
"""

private let overpass = """
{
  "elements": [
    {
      "type": "node",
      "id": 10,
      "lat": 52.40,
      "lon": 4.70,
      "tags": {"highway": "speed_camera", "maxspeed": "100", "direction": "90"}
    },
    {
      "type": "node",
      "id": 11,
      "lat": 52.41,
      "lon": 4.71,
      "tags": {"enforcement": "traffic_signals", "maxspeed": "50"}
    },
    {
      "type": "relation",
      "id": 77,
      "tags": {"type": "enforcement", "enforcement": "average_speed", "maxspeed": "80", "direction": "N"},
      "members": [
        {"type": "node", "ref": 1, "role": "from", "lat": 52.40, "lon": 4.70},
        {"type": "node", "ref": 2, "role": "to", "lat": 52.42, "lon": 4.72}
      ]
    }
  ]
}
"""
