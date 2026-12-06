import XCTest
@testable import TruckNavCore

final class MotionTests: XCTestCase {
    func testDeadReckoningFollowsThePolyline() {
        let line = northLine(stepMeters: 50, count: 40)
        let cumulative = Geo.cumulative(line)
        var motion = RouteMotion()
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        motion.ingest(
            coordinate: line[0],
            speedKmh: 36,
            courseDegrees: 0,
            route: line,
            cumulative: cumulative,
            now: start
        )
        var shown: MotionSnapshot?
        var clock = start
        var previous = -1.0
        for _ in 0..<108 {
            clock = clock.addingTimeInterval(1.0 / 60.0)
            shown = motion.frame(route: line, cumulative: cumulative, now: clock)
            let along = shown?.alongMeters ?? -1
            XCTAssertGreaterThanOrEqual(along, previous - 0.001)
            previous = along
        }
        XCTAssertEqual(shown?.alongMeters ?? -1, 18, accuracy: 2)
        XCTAssertTrue(shown?.snapped == true)
    }

    func testANewFixDoesNotJumpTheShownPosition() {
        let line = northLine(stepMeters: 10, count: 80)
        let cumulative = Geo.cumulative(line)
        var motion = RouteMotion()
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        motion.ingest(coordinate: line[0], speedKmh: 36, courseDegrees: 0, route: line, cumulative: cumulative, now: start)
        var clock = start
        var last = 0.0
        for _ in 0..<60 {
            clock = clock.addingTimeInterval(1.0 / 60.0)
            last = motion.frame(route: line, cumulative: cumulative, now: clock)?.alongMeters ?? last
        }
        let ahead = line[6]
        motion.ingest(coordinate: ahead, speedKmh: 36, courseDegrees: 0, route: line, cumulative: cumulative, now: clock)
        let next = motion.frame(route: line, cumulative: cumulative, now: clock.addingTimeInterval(1.0 / 60.0))
        let step = (next?.alongMeters ?? 0) - last
        XCTAssertGreaterThan(step, 0)
        XCTAssertLessThan(step, 2, "a 60 m correction must blend in, not jump")
    }

    func testFrameStepStaysCheapOnALongRoute() {
        let line = northLine(stepMeters: 20, count: 2_000)
        let cumulative = Geo.cumulative(line)
        var motion = RouteMotion()
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        motion.ingest(coordinate: line[0], speedKmh: 80, courseDegrees: 0, route: line, cumulative: cumulative, now: start)
        var clock = start
        let began = Date()
        for _ in 0..<120 {
            clock = clock.addingTimeInterval(1.0 / 60.0)
            _ = motion.frame(route: line, cumulative: cumulative, now: clock)
        }
        let each = Date().timeIntervalSince(began) / 120 * 1_000
        XCTAssertLessThan(each, 2)
    }

    func testAStopDoesNotDrift() {
        let line = northLine(stepMeters: 50, count: 20)
        let cumulative = Geo.cumulative(line)
        var motion = RouteMotion()
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        motion.ingest(coordinate: line[0], speedKmh: 36, courseDegrees: 0, route: line, cumulative: cumulative, now: start)
        var clock = start
        for _ in 0..<30 {
            clock = clock.addingTimeInterval(1.0 / 30.0)
            _ = motion.frame(route: line, cumulative: cumulative, now: clock)
        }
        motion.ingest(coordinate: line[2], speedKmh: 0.4, courseDegrees: 0, route: line, cumulative: cumulative, now: clock)
        let stopped = motion.frame(route: line, cumulative: cumulative, now: clock)?.alongMeters ?? -1
        for _ in 0..<30 {
            clock = clock.addingTimeInterval(1.0 / 30.0)
            let later = motion.frame(route: line, cumulative: cumulative, now: clock)?.alongMeters ?? -2
            XCTAssertEqual(later, stopped, accuracy: 0.05)
        }
    }

    func testOffRouteUsesTheRawFix() {
        let line = northLine(stepMeters: 50, count: 10)
        let cumulative = Geo.cumulative(line)
        let aside = Coordinate(latitude: line[0].latitude, longitude: line[0].longitude + 0.01)
        var motion = RouteMotion()
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        motion.ingest(coordinate: aside, speedKmh: 40, courseDegrees: 90, route: line, cumulative: cumulative, now: start)
        var clock = start
        var shown: MotionSnapshot?
        for _ in 0..<36 {
            clock = clock.addingTimeInterval(1.0 / 30.0)
            shown = motion.frame(route: line, cumulative: cumulative, now: clock)
        }
        XCTAssertEqual(shown?.snapped, false)
        XCTAssertLessThan(Geo.meters(aside, shown?.coordinate ?? line[0]), 40)
        XCTAssertGreaterThan(Geo.meters(line[0], shown?.coordinate ?? line[0]), 100)
    }

    func testHeadingTakesTheShortTurnAcrossNorth() {
        let stepped = RouteMotion.smoothHeading(current: 350, target: 10, dt: 0.2, tau: 0.35)
        XCTAssertGreaterThan(stepped, 350)
        XCTAssertLessThan(stepped, 360)
        XCTAssertEqual(Geo.lerpAngle(from: 350, to: 10, fraction: 1), 10, accuracy: 0.001)
        XCTAssertEqual(Geo.shortestTurn(from: 350, to: 10), 20, accuracy: 0.001)
        XCTAssertEqual(Geo.shortestTurn(from: 10, to: 350), -20, accuracy: 0.001)
    }

    private func northLine(stepMeters: Double, count: Int) -> [Coordinate] {
        let start = Coordinate(latitude: 52.0, longitude: 4.8)
        return (0..<count).map { index in
            Coordinate(latitude: start.latitude + (Double(index) * stepMeters) / 111_132, longitude: start.longitude)
        }
    }
}
