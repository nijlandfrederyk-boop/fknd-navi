import XCTest
@testable import TruckNavCore

final class GuidanceParsingTests: XCTestCase {
    func testParsesLanesSignpostSpeedLimitAndASecondRoute() throws {
        let routes = try RouteResponse.parseAll(Data(fixture.utf8))
        XCTAssertEqual(routes.count, 2)

        let first = routes[0]
        XCTAssertEqual(first.summary.travelTimeSeconds, 900)
        XCTAssertEqual(first.summary.trafficDelaySeconds, 180)
        XCTAssertEqual(first.summary.lengthMeters, 18_000)
        XCTAssertEqual(first.speedSections.map(\.maxSpeedKmh), [100])

        let step = try XCTUnwrap(first.steps.first { $0.maneuver == "MOTORWAY_EXIT_RIGHT" })
        XCTAssertEqual(step.exitNumber, "4")
        XCTAssertEqual(step.signpostText, "Utrecht")
        XCTAssertEqual(step.towardsRoadName, "Amsterdam")
        XCTAssertEqual(step.roadNumbers, ["A2"])
        XCTAssertEqual(step.signLine, "A2 Utrecht / Amsterdam")
        XCTAssertEqual(step.exitLabel, "Afrit 4")

        XCTAssertEqual(first.laneSections.count, 1)
        let lanes = first.laneSections[0].lanes
        XCTAssertEqual(lanes.count, 3)
        XCTAssertFalse(lanes[0].recommended)
        XCTAssertFalse(lanes[1].recommended)
        XCTAssertTrue(lanes[2].recommended)
        XCTAssertEqual(lanes[2].follow, "SLIGHT_RIGHT")
        XCTAssertEqual(lanes[2].displayDirection, "SLIGHT_RIGHT")

        XCTAssertEqual(routes[1].summary.travelTimeSeconds, 1_200)
        XCTAssertEqual(routes[1].summary.lengthMeters, 15_000)
        XCTAssertEqual(routes[1].summary.trafficDelaySeconds, 60)
        XCTAssertEqual(routes[1].laneSections.count, 0)

        let titles = RouteChoiceLabel.titles(for: routes)
        XCTAssertEqual(titles[0], "Snelste")
        XCTAssertEqual(titles[1], "Kortste · Minste vertraging")
        XCTAssertEqual(RouteChoiceLabel.fastestIndex(routes), 0)
    }

    func testMissingLaneDataStaysEmpty() throws {
        let route = try RouteResponse.parse(Data(noLanes.utf8))
        XCTAssertTrue(route.laneSections.isEmpty)
        XCTAssertNil(route.steps[0].signLine)
    }

    func testFasterOfferNeedsFiveMinutesAndADifferentRoad() {
        let current = line(longitude: 4.8, id: "now")
        let same = line(longitude: 4.8, id: "same", travel: 400)
        let bitFaster = line(longitude: 4.85, id: "bit", travel: 700)
        let muchFaster = line(longitude: 4.85, id: "fast", travel: 200)
        let remaining = 900
        let offer = RouteRefresh.fasterOffer(
            currentRemainingSeconds: remaining,
            currentSuffix: current.points,
            candidates: [same, bitFaster, muchFaster]
        )
        XCTAssertEqual(offer?.route.id, "fast")
        XCTAssertEqual(offer?.savedSeconds, 700)
        XCTAssertEqual(offer?.savedMinutes, 12)
        XCTAssertNil(RouteRefresh.fasterOffer(
            currentRemainingSeconds: remaining,
            currentSuffix: current.points,
            candidates: [same, bitFaster]
        ))
    }

    func testSpeedCapAndCameraDistance() {
        XCTAssertEqual(SpeedPolicy.applicable(roadLimit: 100, truckMax: 80), 80)
        XCTAssertEqual(SpeedPolicy.applicable(roadLimit: 50, truckMax: 80), 50)
        XCTAssertFalse(SpeedPolicy.isOver(speedKmh: 82, applicable: 80))
        XCTAssertTrue(SpeedPolicy.isOver(speedKmh: 84, applicable: 80))
        XCTAssertGreaterThan(DriveCamera.distanceMeters(speedKmh: 90), DriveCamera.distanceMeters(speedKmh: 30))
        XCTAssertEqual(DriveCamera.pitchDegrees, 55, accuracy: 0.1)
        let smoothed = SpeedSmooth.next(previous: 70, sample: 90)
        XCTAssertEqual(smoothed, 77, accuracy: 0.1)
    }
}

private func line(longitude: Double, id: String, travel: Int = 600) -> PlannedRoute {
    let points = (0..<8).map { index in
        Coordinate(latitude: 52.0 + Double(index) * 0.01, longitude: longitude)
    }
    return PlannedRoute(
        id: id,
        points: points,
        steps: [],
        speedSections: [],
        summary: RouteSummary(lengthMeters: 8_000, travelTimeSeconds: travel, trafficDelaySeconds: 0)
    )
}

private let fixture = """
{
  "routes": [
    {
      "summary": {
        "lengthInMeters": 18000,
        "travelTimeInSeconds": 900,
        "trafficDelayInSeconds": 180
      },
      "legs": [
        { "points": [
          {"latitude": 52.30, "longitude": 4.80},
          {"latitude": 52.40, "longitude": 4.90}
        ]}
      ],
      "sections": [
        {
          "startPointIndex": 0,
          "endPointIndex": 1,
          "sectionType": "SPEED_LIMIT",
          "maxSpeedLimitInKmh": 100
        },
        {
          "startPointIndex": 0,
          "endPointIndex": 1,
          "sectionType": "LANES",
          "lanes": [
            {"directions": ["STRAIGHT"]},
            {"directions": ["STRAIGHT"]},
            {"directions": ["SLIGHT_RIGHT"], "follow": "SLIGHT_RIGHT"}
          ]
        }
      ],
      "guidance": {
        "instructions": [
          {
            "routeOffsetInMeters": 400,
            "pointIndex": 1,
            "maneuver": "MOTORWAY_EXIT_RIGHT",
            "message": "Neem afrit 4.",
            "street": "A2",
            "roadNumbers": ["A2"],
            "exitNumber": "4",
            "signpostText": "Utrecht",
            "towardsRoadName": "Amsterdam"
          }
        ]
      }
    },
    {
      "summary": {
        "lengthInMeters": 15000,
        "travelTimeInSeconds": 1200,
        "trafficDelayInSeconds": 60
      },
      "legs": [
        { "points": [
          {"latitude": 52.30, "longitude": 4.70},
          {"latitude": 52.36, "longitude": 4.75}
        ]}
      ],
      "sections": [],
      "guidance": { "instructions": [] }
    }
  ]
}
"""

private let noLanes = """
{
  "routes": [
    {
      "summary": {"lengthInMeters": 1000, "travelTimeInSeconds": 80, "trafficDelayInSeconds": 0},
      "legs": [{ "points": [
        {"latitude": 52.1, "longitude": 4.8},
        {"latitude": 52.2, "longitude": 4.9}
      ]}],
      "guidance": {"instructions": [
        {"routeOffsetInMeters": 0, "pointIndex": 0, "maneuver": "DEPART", "message": "Vertrek."}
      ]}
    }
  ]
}
"""
