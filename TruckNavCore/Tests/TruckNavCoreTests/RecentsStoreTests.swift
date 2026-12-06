import XCTest
@testable import TruckNavCore

final class RecentsStoreTests: XCTestCase {
    func testAddKeepsTenNewestAndDropsDuplicates() {
        let first = place("a", "Alkmaar", 52.63, 4.75)
        let second = place("b", "Haarlem", 52.38, 4.64)
        let again = place("a2", "alkmaar", 52.6301, 4.7501)
        var stored = RecentsStore.add(first, to: [])
        stored = RecentsStore.add(second, to: stored)
        stored = RecentsStore.add(again, to: stored)
        XCTAssertEqual(stored.map(\.title), ["alkmaar", "Haarlem"])
        XCTAssertEqual(stored.count, 2)
        var many: [Place] = []
        for index in 0..<15 {
            many = RecentsStore.add(place("id-\(index)", "P\(index)", 50 + Double(index), 4), to: many)
        }
        XCTAssertEqual(many.count, 10)
        XCTAssertEqual(many.first?.id, "id-14")
        XCTAssertEqual(many.last?.id, "id-5")
    }

    func testSwipeDeleteAndClear() {
        let stored = [
            place("a", "A", 52, 4),
            place("b", "B", 53, 5)
        ]
        let removed = RecentsStore.removing(at: IndexSet(integer: 0), from: stored)
        XCTAssertEqual(removed.map(\.id), ["b"])
        XCTAssertTrue(RecentsStore.removing(at: IndexSet(integer: 0), from: removed).isEmpty)
    }

    func testRowTapRoutesAndStarOnlyFavorites() {
        XCTAssertEqual(RecentTap.resolve(hit: .row, placeID: "schiphol"), .route(id: "schiphol"))
        XCTAssertEqual(RecentTap.resolve(hit: .star, placeID: "schiphol"), .favorite(id: "schiphol"))
        XCTAssertNotEqual(
            RecentTap.resolve(hit: .row, placeID: "schiphol"),
            RecentTap.resolve(hit: .star, placeID: "schiphol")
        )
    }

    func testDirectStartChoosesTheFastestRoute() {
        XCTAssertEqual(AfterRoutes.decide(directStart: false), .choice)
        XCTAssertEqual(AfterRoutes.decide(directStart: true), .startFastest)
    }

    private func place(_ id: String, _ title: String, _ lat: Double, _ lon: Double) -> Place {
        Place(id: id, title: title, subtitle: "", coordinate: Coordinate(latitude: lat, longitude: lon))
    }
}
