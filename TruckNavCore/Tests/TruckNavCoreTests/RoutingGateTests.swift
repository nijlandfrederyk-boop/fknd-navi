import XCTest
@testable import TruckNavCore

final class RoutingGateTests: XCTestCase {
    func testStartStaysAvailableOnceRoutesExist() {
        var gate = RoutingGate()
        XCTAssertFalse(gate.canStart)
        XCTAssertEqual(gate.startTitle, "Start")
        gate.begin()
        XCTAssertTrue(gate.isRouting)
        XCTAssertFalse(gate.canStart)
        XCTAssertEqual(gate.startTitle, "Route berekenen…")
        gate.finished(success: true, message: nil)
        XCTAssertFalse(gate.isRouting)
        XCTAssertTrue(gate.canStart)
        XCTAssertEqual(gate.startTitle, "Start")
        gate.begin()
        XCTAssertTrue(gate.isRouting)
        XCTAssertTrue(gate.canStart)
        XCTAssertEqual(gate.startTitle, "Start")
    }

    func testTimeoutAndFailureClearTheSpinner() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertFalse(RoutingGate.timedOut(since: start, now: start.addingTimeInterval(14.9)))
        XCTAssertTrue(RoutingGate.timedOut(since: start, now: start.addingTimeInterval(15)))
        var gate = RoutingGate()
        gate.begin()
        gate.finished(success: false, message: "De routeaanvraag duurde te lang. Probeer opnieuw.")
        XCTAssertFalse(gate.isRouting)
        XCTAssertFalse(gate.canStart)
        XCTAssertEqual(gate.failure, "De routeaanvraag duurde te lang. Probeer opnieuw.")
        gate.begin()
        gate.cancel()
        XCTAssertFalse(gate.isRouting)
    }

    func testDisplayPolylineDropsPointsOnAStraightRoad() {
        let start = Coordinate(latitude: 52, longitude: 4.8)
        let points = (0..<400).map { index in
            Coordinate(latitude: start.latitude + Double(index) * 10 / 111_132, longitude: start.longitude)
        }
        let simplified = PolylineDisplay.simplify(points, minSpacing: 80, maxCount: 50)
        XCTAssertLessThan(simplified.count, points.count)
        XCTAssertEqual(simplified.first, points.first)
        XCTAssertEqual(simplified.last, points.last)
        XCTAssertLessThanOrEqual(simplified.count, 50)
    }
}
