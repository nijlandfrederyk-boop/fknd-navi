import XCTest
@testable import TruckNavCore

final class TomTomKeyResolverTests: XCTestCase {
    func testSavedKeyOverridesBundled() {
        let choice = TomTomKeyResolver.resolve(saved: "user-key", bundled: "bundled-key")
        XCTAssertEqual(choice?.source, .saved)
        XCTAssertEqual(choice?.key, "user-key")
    }

    func testEmptySavedKeyUsesBundled() {
        let missing = TomTomKeyResolver.resolve(saved: nil, bundled: "bundled-key")
        XCTAssertEqual(missing?.source, .bundled)
        XCTAssertEqual(missing?.key, "bundled-key")

        let blank = TomTomKeyResolver.resolve(saved: "   ", bundled: "bundled-key")
        XCTAssertEqual(blank?.source, .bundled)
        XCTAssertEqual(blank?.key, "bundled-key")
    }

    func testEmptyBundledKeyIsNotUsed() {
        XCTAssertNil(TomTomKeyResolver.resolve(saved: nil, bundled: ""))
        XCTAssertNil(TomTomKeyResolver.resolve(saved: nil, bundled: "  "))
        XCTAssertNil(TomTomKeyResolver.resolve(saved: "", bundled: nil))
    }
}
