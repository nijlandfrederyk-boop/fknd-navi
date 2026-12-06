import XCTest
@testable import TruckNavCore

final class DriverTests: XCTestCase {
    func testSuggestionsMergeTheSamePlaceAndKeepADifferentOne() {
        let apple = PlaceSuggestion(
            id: "apple-ah",
            title: "Albert Heijn DC Zaandam",
            address: "Max Havelaarlaan, Zaandam",
            distanceMeters: nil,
            coordinate: nil,
            source: .apple
        )
        let tomtom = PlaceSuggestion(
            id: "tt-ah",
            title: "Albert Heijn Zaandam",
            address: "Max Havelaarlaan 1, 1506 MZ Zaandam",
            distanceMeters: 12_400,
            coordinate: Coordinate(latitude: 52.45, longitude: 4.82),
            source: .tomtom
        )
        let other = PlaceSuggestion(
            id: "tt-kn",
            title: "Kuehne+Nagel Venlo",
            address: "Celsiusweg 40, Venlo",
            distanceMeters: 168_000,
            coordinate: Coordinate(latitude: 51.37, longitude: 6.17),
            source: .tomtom
        )
        let merged = SuggestionList.merge(apple: [apple], tomtom: [tomtom, other])
        XCTAssertEqual(merged.count, 2)
        XCTAssertEqual(merged[0].source, .apple)
        XCTAssertEqual(merged[0].coordinate?.latitude ?? 0, 52.45, accuracy: 0.001)
        XCTAssertEqual(merged[0].distanceMeters, 12_400)
        XCTAssertEqual(merged[1].title, "Kuehne+Nagel Venlo")
    }

    func testNearbyCoordinatesCollapseEvenWhenTheNamesDiffer() {
        let left = PlaceSuggestion(
            id: "a", title: "DC Zaandam", address: "Zaandam", distanceMeters: 100,
            coordinate: Coordinate(latitude: 52.4500, longitude: 4.8200), source: .apple
        )
        let right = PlaceSuggestion(
            id: "b", title: "Magazijn", address: "Amsterdam", distanceMeters: 90,
            coordinate: Coordinate(latitude: 52.4502, longitude: 4.8201), source: .tomtom
        )
        XCTAssertEqual(SuggestionList.merge(apple: [left], tomtom: [right]).count, 1)
    }

    func testDrivingClockStartsAboveTenAndResetsAfterFortyFiveMinutes() {
        var clock = DrivingClock(dayKey: "2026-12-06")
        add(&clock, speed: 8, seconds: 120, now: date("2026-12-06T08:00:00Z"))
        XCTAssertEqual(clock.drivingTodaySeconds, 0)
        add(&clock, speed: 40, seconds: 600, now: date("2026-12-06T08:10:00Z"))
        XCTAssertEqual(clock.continuousSeconds, 600)
        XCTAssertEqual(clock.drivingTodaySeconds, 600)
        let before = clock.continuousSeconds
        add(&clock, speed: 80, seconds: 13_800, now: date("2026-12-06T12:00:00Z"))
        XCTAssertEqual(DrivingClock.crossedWarning(before: before, after: clock.continuousSeconds), .thirty)
        add(&clock, speed: 0, seconds: 45 * 60, now: date("2026-12-06T12:45:00Z"))
        XCTAssertEqual(clock.continuousSeconds, 0)
        XCTAssertEqual(clock.breakRemaining, 0)
        XCTAssertEqual(clock.drivingTodaySeconds, 600 + 13_800)
    }

    func testTenMinuteWarningAndBreakAddedToTheArrival() {
        let before = Int(DrivingClock.continuousLimit) - 11 * 60
        let after = Int(DrivingClock.continuousLimit) - 9 * 60
        XCTAssertEqual(DrivingClock.crossedWarning(before: before, after: after), .ten)
        XCTAssertNil(DrivingClock.crossedWarning(before: after, after: after + 30))
        let extra = DrivingClock.extraBreakSeconds(continuous: 4 * 3600, breakTaken: 0, remainingTravel: 40 * 60)
        XCTAssertEqual(extra, 45 * 60)
        XCTAssertEqual(DrivingClock.extraBreakSeconds(continuous: 20 * 60, breakTaken: 0, remainingTravel: 30 * 60), 0)
    }

    func testBreakWarningMentionsShowerParkings() {
        XCTAssertEqual(
            DrivingWarning.thirty.dutch(showerParkings: 3),
            "Pauze over 30 min: 3 parkings met douche binnen bereik"
        )
        XCTAssertEqual(DrivingWarning.ten.dutch(showerParkings: 0), "Pauze over 10 minuten.")
    }

    func testFacilityTagsStayUnknownWhenTheyAreMissing() {
        let tags = [
            "amenity": "parking",
            "hgv": "yes",
            "shower": "yes",
            "toilets": "no",
            "fee": "no",
            "supervised": "yes",
            "capacity:hgv": "24",
            "opening_hours": "24/7",
            "hgv:overnight": "yes",
            "internet_access": "wlan",
            "fuel:diesel": "yes",
            "fuel:adblue": "no",
            "shower:note": "limited"
        ]
        let facilities = FacilityReader.read(tags)
        XCTAssertEqual(facilities.shower, .yes)
        XCTAssertEqual(facilities.toilet, .no)
        XCTAssertEqual(facilities.food, .unknown)
        XCTAssertEqual(facilities.supervised, .yes)
        XCTAssertEqual(facilities.fee, .no)
        XCTAssertEqual(facilities.capacityHGV, 24)
        XCTAssertEqual(facilities.openingHours, "24/7")
        XCTAssertEqual(facilities.overnight, .yes)
        XCTAssertEqual(facilities.wifi, .yes)
        XCTAssertEqual(facilities.diesel, .yes)
        XCTAssertEqual(facilities.adblue, .no)
        XCTAssertEqual(FacilityReader.read(["shower": "limited"]).shower, .unknown)
        XCTAssertEqual(FacilityReader.read([:]).shower, .unknown)
        XCTAssertEqual(FacilityReader.read(["highway": "services", "name": "De Horn"]).food, .yes)
        XCTAssertEqual(FacilityReader.read(["charge": "8 EUR"]).fee, .yes)
    }

    func testNearbyShowerAndFoodDoNotInventANo() {
        var facilities = ParkingFacilities()
        FacilityReader.apply(nearby: ["amenity": "shower"], to: &facilities)
        FacilityReader.apply(nearby: ["amenity": "fast_food", "name": "Burger"], to: &facilities)
        FacilityReader.apply(nearby: ["fuel:adblue": "yes"], to: &facilities)
        XCTAssertEqual(facilities.shower, .yes)
        XCTAssertEqual(facilities.food, .yes)
        XCTAssertEqual(facilities.foodName, "Burger")
        XCTAssertEqual(facilities.adblue, .yes)
        XCTAssertEqual(facilities.diesel, .unknown)
        XCTAssertEqual(facilities.toilet, .unknown)
        let filter = ParkingFilter(shower: true, free: true, supervised: false, overnight: false)
        let paid = TruckPlace(id: "1", name: "P", kind: .parking, coordinate: Coordinate(latitude: 52, longitude: 4), facilities: facilities)
        XCTAssertFalse(filter.allows(paid))
        var free = facilities
        free.fee = .no
        let spot = TruckPlace(id: "2", name: "P", kind: .parking, coordinate: Coordinate(latitude: 52, longitude: 4), facilities: free)
        XCTAssertTrue(ParkingFilter(shower: true, free: true).allows(spot))
    }

    func testOverpassPlacesParseFacilitiesZonesAndNearbyDiesel() throws {
        let parsed = try OverpassPlaces.parse(Data(sample.utf8))
        let parking = try XCTUnwrap(parsed.places.first { $0.id == "way/10" })
        XCTAssertEqual(parking.name, "De Horn")
        XCTAssertEqual(parking.facilities.shower, .yes)
        XCTAssertEqual(parking.facilities.diesel, .yes)
        XCTAssertEqual(parking.facilities.food, .yes)
        XCTAssertEqual(parking.facilities.adblue, .unknown)
        XCTAssertEqual(parsed.zones.map(\.name), ["Milieuzone Amsterdam"])
        XCTAssertNil(EmissionNotice.message(zoneName: "Milieuzone Amsterdam", emission: .euro6))
        let warning = EmissionNotice.message(zoneName: "Milieuzone Amsterdam", emission: .euro4)
        XCTAssertTrue(warning?.contains("Alleen ter informatie") == true)
        XCTAssertTrue(warning?.contains("Euro 4") == true)
    }

    func testTripLogQuotesCommas() {
        let trip = TripEntry(
            id: "1",
            date: ISO8601DateFormatter().date(from: "2026-12-06T08:00:00Z") ?? Date(),
            from: "Haarlem, Noord",
            to: "Venlo",
            kilometers: 12.5,
            drivingSeconds: 1800
        )
        let csv = TripLog.csv([trip])
        XCTAssertTrue(csv.hasPrefix("datum,van,naar,km,rijtijd_min"))
        XCTAssertTrue(csv.contains("\"Haarlem, Noord\""))
        XCTAssertTrue(csv.contains("12.5"))
        XCTAssertTrue(csv.contains(",30"))
    }

    func testOldVehicleJSONStillDecodes() throws {
        let json = """
        {"heightMeters":4,"widthMeters":2.55,"lengthMeters":16.5,"totalWeightKg":40000,"axleWeightKg":11500,"axleCount":5,"maxSpeedKmh":80,"adr":"geen","hazmat":[]}
        """.data(using: .utf8)!
        let profile = try JSONDecoder().decode(VehicleProfile.self, from: json)
        XCTAssertEqual(profile.name, "Trekker + oplegger")
        XCTAssertEqual(profile.engine, .combustion)
        XCTAssertTrue(profile.adrEnabled)
        let data = try JSONEncoder().encode(profile)
        let again = try JSONDecoder().decode(VehicleProfile.self, from: data)
        XCTAssertEqual(again, profile)
    }

    private func add(_ clock: inout DrivingClock, speed: Double, seconds: Int, now: Date) {
        var left = seconds
        while left > 0 {
            let step = min(60, left)
            clock.tick(speedKmh: speed, elapsed: TimeInterval(step), now: now)
            left -= step
        }
    }

    private func date(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text) ?? Date()
    }
}

private let sample = """
{
  "elements": [
    {
      "type": "way",
      "id": 10,
      "center": {"lat": 52.40, "lon": 4.70},
      "tags": {
        "amenity": "parking",
        "hgv": "designated",
        "name": "De Horn",
        "fee": "yes",
        "toilets": "yes"
      }
    },
    {
      "type": "node",
      "id": 11,
      "lat": 52.4004,
      "lon": 4.7002,
      "tags": {"amenity": "shower"}
    },
    {
      "type": "node",
      "id": 12,
      "lat": 52.4005,
      "lon": 4.7003,
      "tags": {"amenity": "restaurant", "name": "Wegrestaurant"}
    },
    {
      "type": "node",
      "id": 13,
      "lat": 52.4010,
      "lon": 4.7010,
      "tags": {"fuel:diesel": "yes"}
    },
    {
      "type": "relation",
      "id": 90,
      "center": {"lat": 52.37, "lon": 4.90},
      "tags": {"boundary": "low_emission_zone", "name": "Milieuzone Amsterdam"}
    }
  ]
}
"""
