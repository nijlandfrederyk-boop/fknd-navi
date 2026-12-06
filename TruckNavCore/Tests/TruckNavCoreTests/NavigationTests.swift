import XCTest
@testable import TruckNavCore

final class NavigationTests: XCTestCase {
    func testProgressPicksTheNextManeuverAndSpeedLimit() {
        let route = sampleRoute()
        let here = route.points[2]
        let progress = RouteProgressor.progress(location: here, route: route, horizontalAccuracy: 8)
        XCTAssertFalse(progress.offRoute)
        XCTAssertLessThan(progress.distanceToRouteMeters, 15)
        XCTAssertEqual(progress.nextStep?.message, "Sla rechtsaf.")
        XCTAssertEqual(progress.speedLimitKmh, 50)
        XCTAssertGreaterThan(progress.distanceRemainingMeters, 100)
    }

    func testLaterSectionUsesTheHigherLimit() {
        let route = sampleRoute()
        let here = route.points[12]
        let progress = RouteProgressor.progress(location: here, route: route, horizontalAccuracy: 8)
        XCTAssertEqual(progress.speedLimitKmh, 100)
        XCTAssertEqual(progress.nextStep?.maneuver, "ARRIVE")
    }

    func testOffRouteNeedsAConfidentFix() {
        let route = sampleRoute()
        let start = route.points[0]
        let lonStep = 100 / (111_320 * cos(start.latitude * .pi / 180))
        let aside = Coordinate(latitude: start.latitude, longitude: start.longitude + lonStep * 1.2)
        let off = RouteProgressor.progress(location: aside, route: route, horizontalAccuracy: 10)
        XCTAssertTrue(off.offRoute)
        XCTAssertGreaterThan(off.distanceToRouteMeters, 65)
        let sloppy = RouteProgressor.progress(location: aside, route: route, horizontalAccuracy: 80)
        XCTAssertFalse(sloppy.offRoute)
    }

    func testQuietUpdateVersusADifferentRoad() {
        let route = sampleRoute()
        let same = PlannedRoute(points: route.points, steps: [], speedSections: [], summary: route.summary)
        XCTAssertEqual(RouteRefresh.decide(currentSuffix: route.points, proposed: same, forced: false), .updateQuietly)
        let shifted = route.points.map { Coordinate(latitude: $0.latitude, longitude: $0.longitude + 0.02) }
        let other = PlannedRoute(points: shifted, steps: [], speedSections: [], summary: route.summary)
        XCTAssertEqual(RouteRefresh.decide(currentSuffix: route.points, proposed: other, forced: false), .reroute)
        XCTAssertEqual(RouteRefresh.decide(currentSuffix: route.points, proposed: other, forced: true), .reroute)
        let empty = PlannedRoute(points: [route.points[0]], steps: [], speedSections: [], summary: route.summary)
        XCTAssertEqual(RouteRefresh.decide(currentSuffix: route.points, proposed: empty, forced: false), .keep)
    }

    func testManeuverSpeechUsesTheClosestBandOnce() {
        let far = Announcements.maneuver(identity: "a", distanceMeters: 1200, message: "Sla rechtsaf.", already: [])
        XCTAssertNil(far)
        let first = Announcements.maneuver(identity: "a", distanceMeters: 800, message: "Sla rechtsaf.", already: [])
        XCTAssertEqual(first?.cue.text, "Over 1 kilometer. Sla rechtsaf.")
        let again = Announcements.maneuver(identity: "a", distanceMeters: 700, message: "Sla rechtsaf.", already: first?.mark ?? [])
        XCTAssertNil(again)
        let close = Announcements.maneuver(
            identity: "a",
            distanceMeters: 30,
            message: "Sla rechtsaf.",
            signLine: "A9 Beverwijk",
            laneHint: "Volg de rechter rijstrook.",
            already: []
        )
        XCTAssertEqual(close?.cue.text, "Nu. Sla rechtsaf. A9 Beverwijk. Volg de rechter rijstrook.")
        XCTAssertTrue(close?.mark.contains("m-a-1000") == true)
        XCTAssertTrue(close?.mark.contains("m-a-300") == true)
        XCTAssertTrue(close?.mark.contains("m-a-40") == true)
        let jumped = Announcements.maneuver(identity: "a", distanceMeters: 600, message: "Sla rechtsaf.", already: close?.mark ?? [])
        XCTAssertNil(jumped)
    }

    func testCameraSpeech() {
        let cue = Announcements.camera(cameraID: "n1", kind: .fixed, distanceMeters: 400, maxSpeedKmh: 100, already: [])
        XCTAssertEqual(cue?.cue.text, "Flitser over 500 meter. Maximum 100 kilometer per uur.")
        let section = Announcements.camera(cameraID: "r1", kind: .averageStart, distanceMeters: 180, maxSpeedKmh: 80, already: [])
        XCTAssertEqual(section?.cue.text, "Trajectcontrole begint over 200 meter. Maximum 80 kilometer per uur.")
        let red = Announcements.cameraBanner(kind: .redLight, distanceMeters: 120, maxSpeedKmh: nil)
        XCTAssertEqual(red, "Roodlichtcamera over 120 meter.")
    }

    func testCameraOnTheRouteIsWarnedAndAParallelRoadIsNot() {
        let route = sampleRoute()
        let progress = RouteProgressor.progress(location: route.points[2], route: route, horizontalAccuracy: 5)
        let along = route.cumulativeMeters[6]
        XCTAssertGreaterThan(along - progress.distanceAlongMeters, 25)
        XCTAssertLessThan(along - progress.distanceAlongMeters, 700)
        let onRoute = SpeedCamera(id: "on", coordinate: route.points[6], kind: .fixed, maxSpeedKmh: 50, directionDegrees: 0)
        let parallel = SpeedCamera(
            id: "side",
            coordinate: Coordinate(latitude: route.points[6].latitude, longitude: route.points[6].longitude + 0.004),
            kind: .fixed,
            directionDegrees: 0
        )
        let wrongWay = SpeedCamera(id: "east", coordinate: route.points[6], kind: .fixed, directionDegrees: 90)
        let hits = CameraWarnings.ahead(progress: progress, route: route, cameras: [onRoute, parallel, wrongWay], enabled: true)
        XCTAssertEqual(hits.map(\.camera.id), ["on"])
        XCTAssertTrue(hits[0].message.contains("Flitser"))
        XCTAssertTrue(CameraWarnings.ahead(progress: progress, route: route, cameras: [onRoute], enabled: false).isEmpty)
    }
}

private func sampleRoute() -> PlannedRoute {
    let start = Coordinate(latitude: 52.0, longitude: 4.8)
    var points: [Coordinate] = []
    for index in 0..<16 {
        let latitude = start.latitude + (Double(index) * 100) / 111_132
        points.append(Coordinate(latitude: latitude, longitude: start.longitude))
    }
    let steps = [
        GuidanceStep(id: 0, offsetMeters: 0, pointIndex: 0, coordinate: points[0], maneuver: "DEPART", message: "Vertrek.", street: nil),
        GuidanceStep(id: 8, offsetMeters: 800, pointIndex: 8, coordinate: points[8], maneuver: "TURN_RIGHT", message: "Sla rechtsaf.", street: "A9"),
        GuidanceStep(id: 15, offsetMeters: 1500, pointIndex: 15, coordinate: points[15], maneuver: "ARRIVE", message: "Je bent aangekomen.", street: nil)
    ]
    let limits = [
        SpeedSection(startIndex: 0, endIndex: 8, maxSpeedKmh: 50),
        SpeedSection(startIndex: 9, endIndex: 15, maxSpeedKmh: 100)
    ]
    return PlannedRoute(
        points: points,
        steps: steps,
        speedSections: limits,
        summary: RouteSummary(lengthMeters: 1500, travelTimeSeconds: 120, trafficDelaySeconds: 30)
    )
}
