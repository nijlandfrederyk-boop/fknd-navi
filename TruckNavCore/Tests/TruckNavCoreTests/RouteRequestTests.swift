import XCTest
@testable import TruckNavCore

final class RouteRequestTests: XCTestCase {
    private func truck(adr: ADRTunnelCode = .geen, hazmat: [HazmatLoad] = []) -> VehicleProfile {
        VehicleProfile(
            heightMeters: 4,
            widthMeters: 2.55,
            lengthMeters: 16.5,
            totalWeightKg: 40_000,
            axleWeightKg: 11_500,
            axleCount: 5,
            maxSpeedKmh: 80,
            adr: adr,
            hazmat: hazmat
        )
    }

    private func request(adr: ADRTunnelCode = .geen, hazmat: [HazmatLoad] = [], key: String = "test-sleutel", heading: Int? = nil) -> RouteRequest {
        RouteRequest(
            origin: Coordinate(latitude: 52.3876, longitude: 4.6388),
            destination: Coordinate(latitude: 52.6324, longitude: 4.7490),
            vehicle: truck(adr: adr, hazmat: hazmat),
            apiKey: key,
            headingDegrees: heading
        )
    }

    private func value(_ name: String, in request: RouteRequest) -> [String] {
        request.queryItems.filter { $0.name == name }.compactMap { $0.value }
    }

    func testTruckParametersUseAPointAsDecimalSeparator() {
        let items = request().queryItems
        XCTAssertEqual(value("travelMode", in: request()), ["truck"])
        XCTAssertEqual(value("traffic", in: request()), ["true"])
        XCTAssertEqual(value("language", in: request()), ["nl-NL"])
        XCTAssertEqual(value("instructionsType", in: request()), ["text"])
        XCTAssertEqual(value("vehicleCommercial", in: request()), ["true"])
        XCTAssertEqual(value("vehicleHeight", in: request()), ["4.00"])
        XCTAssertEqual(value("vehicleWidth", in: request()), ["2.55"])
        XCTAssertEqual(value("vehicleLength", in: request()), ["16.50"])
        XCTAssertEqual(value("vehicleWeight", in: request()), ["40000"])
        XCTAssertEqual(value("vehicleAxleWeight", in: request()), ["11500"])
        XCTAssertEqual(value("vehicleNumberOfAxles", in: request()), ["5"])
        XCTAssertEqual(value("vehicleMaxSpeed", in: request()), ["80"])
        XCTAssertEqual(value("vehicleEngineType", in: request()), ["combustion"])
        XCTAssertEqual(value("sectionType", in: request()), ["speedLimit", "traffic", "lanes"])
        XCTAssertEqual(value("maxAlternatives", in: request()), ["2"])
        XCTAssertEqual(value("alternativeType", in: request()), ["anyRoute"])
        XCTAssertEqual(value("key", in: request()), ["test-sleutel"])
        let joined = items.map { $0.value ?? "" }.joined(separator: "&")
        XCTAssertFalse(joined.contains(",00"))
        XCTAssertFalse(joined.contains("4,00"))
    }

    func testGeenOmitsTheADRParameter() {
        XCTAssertTrue(value("vehicleAdrTunnelRestrictionCode", in: request(adr: .geen)).isEmpty)
    }

    func testADRCodesMapStraightThrough() {
        for code in [ADRTunnelCode.B, .C, .D, .E] {
            XCTAssertEqual(value("vehicleAdrTunnelRestrictionCode", in: request(adr: code)), [code.rawValue])
            XCTAssertEqual(code.tomtomParameter, code.rawValue)
        }
        XCTAssertNil(ADRTunnelCode.geen.tomtomParameter)
    }

    func testHazmatLoadTypesRepeatAndStayOnTheEuropeanList() {
        let loads: [HazmatLoad] = [.harmfulToWater, .explosive, .general]
        let values = value("vehicleLoadType", in: request(hazmat: loads))
        XCTAssertEqual(values, [
            "otherHazmatExplosive",
            "otherHazmatGeneral",
            "otherHazmatHarmfulToWater"
        ])
        XCTAssertFalse(values.contains { $0.hasPrefix("USHazmat") })
    }

    func testURLCarriesLocationsAndRefusesAnEmptyKey() {
        let url = request().url()
        XCTAssertEqual(url?.host, "api.tomtom.com")
        XCTAssertTrue(url?.path.contains("/routing/1/calculateRoute/") == true)
        XCTAssertTrue(url?.path.contains("52.38760,4.63880") == true)
        XCTAssertTrue(url?.path.contains("52.63240,4.74900") == true)
        XCTAssertTrue(url?.query?.contains("travelMode=truck") == true)
        XCTAssertTrue(url?.query?.contains("key=test-sleutel") == true)
        XCTAssertNil(request(key: "   ").url())
    }

    func testHeadingIsOptional() {
        XCTAssertTrue(value("vehicleHeading", in: request()).isEmpty)
        XCTAssertEqual(value("vehicleHeading", in: request(heading: 90)), ["90"])
    }

    func testSearchURLIsExplicitAndDutch() {
        let url = SearchRequest(
            query: "Amsterdam Centraal",
            bias: Coordinate(latitude: 52.37, longitude: 4.89),
            apiKey: "abc"
        ).url()
        let absolute = url?.absoluteString ?? ""
        XCTAssertEqual(url?.host, "api.tomtom.com")
        XCTAssertTrue(absolute.contains("/search/2/search/"))
        XCTAssertTrue(absolute.contains("Amsterdam%20Centraal"))
        XCTAssertTrue(absolute.contains("language=nl-NL"))
        XCTAssertTrue(absolute.contains("countrySet=NL"))
        XCTAssertTrue(absolute.contains("52.3700"))
        XCTAssertTrue(absolute.contains("4.8900"))
        XCTAssertNil(SearchRequest(query: "  ", bias: nil, apiKey: "abc").url())
    }

    func testTypeaheadSearchStaysInsideTheFreeCountries() {
        let url = SearchRequest(
            query: "Albert Heijn DC Zaandam",
            bias: Coordinate(latitude: 52.37, longitude: 4.89),
            apiKey: "abc",
            typeahead: true
        ).url()
        let absolute = url?.absoluteString ?? ""
        XCTAssertTrue(absolute.contains("typeahead=true"))
        XCTAssertTrue(absolute.contains("limit=5"))
        XCTAssertTrue(absolute.contains("countrySet=NL"))
        XCTAssertTrue(absolute.contains("geobias=point"))
    }

    func testElectricEngineIsSentAndADRCanBeSwitchedOff() {
        var profile = truck(adr: .C)
        profile.engine = .electric
        profile.adrEnabled = false
        let built = RouteRequest(
            origin: Coordinate(latitude: 52.3, longitude: 4.8),
            destination: Coordinate(latitude: 52.4, longitude: 4.9),
            vehicle: profile,
            apiKey: "abc"
        )
        XCTAssertEqual(value("vehicleEngineType", in: built), ["electric"])
        XCTAssertTrue(value("vehicleAdrTunnelRestrictionCode", in: built).isEmpty)
        XCTAssertEqual(value("vehicleCommercial", in: built), ["true"])
    }
}
