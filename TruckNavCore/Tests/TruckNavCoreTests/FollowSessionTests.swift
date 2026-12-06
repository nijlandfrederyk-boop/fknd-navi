import XCTest
@testable import TruckNavCore

final class FollowSessionTests: XCTestCase {
    func testFollowSurvivesASheetOpenAndClose() {
        var session = FollowSession()
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertTrue(session.following)
        XCTAssertTrue(session.linkRunning)

        session.cover()
        session.userPanned(now: now, navigating: true)
        XCTAssertTrue(session.following, "A pan while the sheet is up is not the driver looking around")
        XCTAssertTrue(session.covered)

        session.reveal()
        XCTAssertFalse(session.covered)
        XCTAssertTrue(session.following)
        XCTAssertTrue(session.linkRunning)
    }

    func testNavigationResumesFollowAfterEightSeconds() {
        var session = FollowSession()
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        session.userPanned(now: now, navigating: true)
        XCTAssertFalse(session.following)
        session.tick(now: now.addingTimeInterval(7.9), navigating: true)
        XCTAssertFalse(session.following)
        session.tick(now: now.addingTimeInterval(8), navigating: true)
        XCTAssertTrue(session.following)
        XCTAssertNil(session.lookUntil)
    }

    func testRecenterRestoresThePresetFollow() {
        var session = FollowSession()
        session.userPanned(now: Date(), navigating: false)
        XCTAssertFalse(session.following)
        XCTAssertNil(session.lookUntil)
        session.recenter()
        XCTAssertTrue(session.following)
        XCTAssertTrue(session.linkRunning)
    }
}
