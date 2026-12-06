import XCTest
@testable import TruckNavCore

final class RouteResponseTests: XCTestCase {
    func testParsesTrafficDelayGuidanceAndSpeedLimit() throws {
        let route = try RouteResponse.parse(Data(sample.utf8))
        XCTAssertEqual(route.summary.lengthMeters, 12000)
        XCTAssertEqual(route.summary.travelTimeSeconds, 900)
        XCTAssertEqual(route.summary.trafficDelaySeconds, 180)
        XCTAssertEqual(route.summary.noTrafficTravelTimeSeconds, 720)
        XCTAssertEqual(route.points.count, 4)
        XCTAssertEqual(route.points.first?.latitude ?? 0, 52.38, accuracy: 0.0001)
        XCTAssertEqual(route.points.last?.longitude ?? 0, 4.70, accuracy: 0.0001)
        XCTAssertEqual(route.steps.count, 2)
        XCTAssertEqual(route.steps[1].maneuver, "TURN_RIGHT")
        XCTAssertEqual(route.steps[1].message, "Sla rechtsaf de A9 op.")
        XCTAssertEqual(route.steps[1].street, "A9")
        XCTAssertEqual(route.speedSections.count, 1)
        XCTAssertEqual(route.speedSections[0].maxSpeedKmh, 80)
        XCTAssertGreaterThan(route.cumulativeMeters.last ?? 0, 0)
    }

    func testIntegerOffsetStillDecodes() throws {
        let route = try RouteResponse.parse(Data(sample.utf8))
        XCTAssertEqual(route.steps[1].offsetMeters, 500, accuracy: 0.1)
    }

    func testEmptyRoutesAreNoRoute() {
        XCTAssertThrowsError(try RouteResponse.parse(Data(#"{"routes":[]}"#.utf8))) { error in
            XCTAssertEqual(error as? RouteParseError, .noRoute)
        }
    }

    func testMalformedJSON() {
        XCTAssertThrowsError(try RouteResponse.parse(Data("{".utf8))) { error in
            XCTAssertEqual(error as? RouteParseError, .malformed)
        }
    }

    func testQuotaMessageStaysFree() {
        let quota = TomTomProblem.classify(status: 429, body: Data())
        XCTAssertEqual(quota, .quotaExceeded)
        XCTAssertTrue(quota?.dutchMessage.contains("limiet") == true)
        XCTAssertTrue(quota?.dutchMessage.contains("niets") == true)
        XCTAssertFalse(quota?.dutchMessage.lowercased().contains("creditcard") == true)

        let forbiddenQuota = TomTomProblem.classify(
            status: 403,
            body: Data(#"{"detailedError":{"code":"QuotaExceeded","message":"quota limit"}}"#.utf8)
        )
        XCTAssertEqual(forbiddenQuota, .quotaExceeded)

        let badKey = TomTomProblem.classify(status: 403, body: Data(#"{"error":"Forbidden"}"#.utf8))
        XCTAssertEqual(badKey, .rejectedKey)
        XCTAssertTrue(badKey?.dutchMessage.contains("sleutel") == true)

        let noRoute = TomTomProblem.classify(
            status: 400,
            body: Data(#"{"detailedError":{"code":"NO_ROUTE_FOUND","message":"NO_ROUTE_FOUND"}}"#.utf8)
        )
        XCTAssertEqual(noRoute, .noRoute)

        let match = TomTomProblem.classify(status: 400, body: Data("MAP_MATCHING_FAILURE".utf8))
        XCTAssertEqual(match, .mapMatch)
        XCTAssertNil(TomTomProblem.classify(status: 200, body: Data()))
    }

    func testSearchResultsPreferThePOIName() throws {
        let places = try SearchResponse.parse(Data(search.utf8))
        XCTAssertEqual(places.count, 2)
        XCTAssertEqual(places[0].title, "Schiphol")
        XCTAssertEqual(places[0].subtitle, "Schiphol, Haarlemmermeer")
        XCTAssertEqual(places[0].coordinate.latitude, 52.31, accuracy: 0.001)
        XCTAssertEqual(places[1].title, "A9, Beverwijk")
        XCTAssertEqual(places[1].subtitle, "Beverwijk")
    }
}

private let sample = """
{
  "routes": [
    {
      "summary": {
        "lengthInMeters": 12000,
        "travelTimeInSeconds": 900,
        "trafficDelayInSeconds": 180,
        "trafficLengthInMeters": 2000,
        "noTrafficTravelTimeInSeconds": 720
      },
      "legs": [
        { "points": [
          {"latitude": 52.38, "longitude": 4.64},
          {"latitude": 52.40, "longitude": 4.66}
        ]},
        { "points": [
          {"latitude": 52.50, "longitude": 4.68},
          {"latitude": 52.63, "longitude": 4.70}
        ]}
      ],
      "sections": [
        {
          "startPointIndex": 0,
          "endPointIndex": 3,
          "sectionType": "SPEED_LIMIT",
          "maxSpeedLimitInKmh": 80
        },
        {
          "startPointIndex": 0,
          "endPointIndex": 2,
          "sectionType": "TRAFFIC",
          "simpleCategory": "JAM",
          "delayInSeconds": 180,
          "effectiveSpeedInKmh": 40
        }
      ],
      "guidance": {
        "instructions": [
          {
            "routeOffsetInMeters": 0,
            "travelTimeInSeconds": 0,
            "pointIndex": 0,
            "maneuver": "DEPART",
            "message": "Rijd naar het noorden.",
            "street": "Stationsplein"
          },
          {
            "routeOffsetInMeters": 500,
            "travelTimeInSeconds": 40,
            "pointIndex": 1,
            "maneuver": "TURN_RIGHT",
            "message": "Sla rechtsaf de A9 op.",
            "street": "A9"
          }
        ]
      }
    }
  ]
}
"""

private let search = """
{
  "results": [
    {
      "type": "POI",
      "id": "poi1",
      "poi": {"name": "Schiphol"},
      "address": {"freeformAddress": "Schiphol, Haarlemmermeer", "municipality": "Haarlemmermeer"},
      "position": {"lat": 52.31, "lon": 4.76}
    },
    {
      "type": "Street",
      "id": "str1",
      "address": {"freeformAddress": "A9, Beverwijk", "municipality": "Beverwijk"},
      "position": {"lat": 52.48, "lon": 4.68}
    }
  ]
}
"""
