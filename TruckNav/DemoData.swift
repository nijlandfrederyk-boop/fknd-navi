import Foundation
import TruckNavCore

enum DemoData {
    static let destination = Place(
        id: "demo-alkmaar",
        title: "Alkmaar",
        subtitle: "Voorbeeldbestemming, Noord-Holland",
        coordinate: Coordinate(latitude: 52.6324, longitude: 4.7490)
    )

    static func route() -> PlannedRoute {
        let start = Coordinate(latitude: 52.3876, longitude: 4.6388)
        var points: [Coordinate] = []
        for index in 0..<36 {
            let north = Double(index) * 450
            let east = sin(Double(index) / 5.5) * 220
            let latitude = start.latitude + north / 111_132
            let longitude = start.longitude + east / (111_320 * cos(start.latitude * .pi / 180))
            points.append(Coordinate(latitude: latitude, longitude: longitude))
        }
        let cumulative = Geo.cumulative(points)
        let steps = [
            GuidanceStep(id: 0, offsetMeters: 0, pointIndex: 0, coordinate: points[0], maneuver: "DEPART", message: "Rijd naar het noorden.", street: "Kruisweg"),
            GuidanceStep(
                id: 12,
                offsetMeters: cumulative[12],
                pointIndex: 12,
                coordinate: points[12],
                maneuver: "MOTORWAY_EXIT_RIGHT",
                message: "Neem de afrit rechts naar de A9.",
                street: "A9",
                signpostText: "Beverwijk",
                roadNumbers: ["A9"],
                exitNumber: "4",
                towardsRoadName: "Alkmaar"
            ),
            GuidanceStep(id: 22, offsetMeters: cumulative[22], pointIndex: 22, coordinate: points[22], maneuver: "KEEP_RIGHT", message: "Houd rechts aan.", street: "A9"),
            GuidanceStep(id: 35, offsetMeters: cumulative[35], pointIndex: 35, coordinate: points[35], maneuver: "ARRIVE", message: "Je bent aangekomen in Alkmaar.", street: nil)
        ]
        let length = Int(cumulative.last ?? 0)
        return PlannedRoute(
            id: "demo",
            points: points,
            steps: steps,
            speedSections: [
                SpeedSection(startIndex: 0, endIndex: 6, maxSpeedKmh: 50),
                SpeedSection(startIndex: 7, endIndex: 35, maxSpeedKmh: 100)
            ],
            summary: RouteSummary(
                lengthMeters: length,
                travelTimeSeconds: max(60, length / 14),
                trafficDelaySeconds: 420,
                noTrafficTravelTimeSeconds: max(60, length / 16)
            ),
            laneSections: [
                LaneSection(startIndex: 8, endIndex: 12, lanes: [
                    LaneInfo(directions: ["STRAIGHT"], follow: nil),
                    LaneInfo(directions: ["STRAIGHT"], follow: nil),
                    LaneInfo(directions: ["SLIGHT_RIGHT"], follow: "SLIGHT_RIGHT")
                ])
            ]
        )
    }

    static func cameras(on route: PlannedRoute) -> [SpeedCamera] {
        let fixedIndex = min(11, route.points.count - 1)
        let bearing = Geo.bearing(route.points[fixedIndex - 1], route.points[fixedIndex])
        return [
            SpeedCamera(id: "demo-fixed", coordinate: route.points[fixedIndex], kind: .fixed, maxSpeedKmh: 80, directionDegrees: bearing),
            SpeedCamera(id: "demo-section", coordinate: route.points[min(18, route.points.count - 1)], kind: .averageStart, maxSpeedKmh: 80, directionDegrees: bearing),
            SpeedCamera(id: "demo-red", coordinate: route.points[min(26, route.points.count - 1)], kind: .redLight, maxSpeedKmh: 50)
        ]
    }

    static func events(on route: PlannedRoute) -> [TrafficEvent] {
        [
            TrafficEvent(id: "demo-file", kind: .congestion, title: "File", detail: "Langzaam verkeer", pin: route.points[16], feed: "actueel"),
            TrafficEvent(id: "demo-afsluiting", kind: .closure, title: "Afsluiting", detail: "Rechterrijstrook dicht bij Beverwijk", pin: route.points[14], line: Array(route.points[13...15]), feed: "afsluitingen"),
            TrafficEvent(id: "demo-ongeval", kind: .accident, title: "Ongeval", detail: "Pechvoertuig op de vluchtstrook", pin: route.points[17], feed: "srti"),
            TrafficEvent(id: "demo-werk", kind: .roadworks, title: "Wegwerkzaamheden", detail: "Verkeer wordt omgeleid", pin: route.points[23], feed: "actueel"),
            TrafficEvent(
                id: "demo-brug",
                kind: .bridge,
                title: "Brugopening",
                detail: "Velserbrug, gepland",
                pin: Coordinate(latitude: 52.460, longitude: 4.650),
                starts: Date().addingTimeInterval(3600),
                ends: Date().addingTimeInterval(4200),
                feed: "bruggen"
            )
        ]
    }

    static func alternatives() -> [PlannedRoute] {
        var fastest = route()
        fastest.id = "fast"
        let length = fastest.summary.lengthMeters
        fastest.summary = RouteSummary(
            lengthMeters: length,
            travelTimeSeconds: 18 * 60,
            trafficDelaySeconds: 7 * 60,
            noTrafficTravelTimeSeconds: 16 * 60
        )
        let shorterPoints = fastest.points.prefix(24).map {
            Coordinate(latitude: $0.latitude + 0.004, longitude: $0.longitude + 0.012)
        }
        let shorter = PlannedRoute(
            id: "short",
            points: Array(shorterPoints),
            steps: [],
            speedSections: [],
            summary: RouteSummary(
                lengthMeters: Int(Double(length) * 0.82),
                travelTimeSeconds: 26 * 60,
                trafficDelaySeconds: 2 * 60
            )
        )
        return [fastest, shorter]
    }

    static let home = Place(
        id: "thuis",
        title: "Thuis",
        subtitle: "Haarlem",
        coordinate: Coordinate(latitude: 52.3876, longitude: 4.6388)
    )

    static let depot = Place(
        id: "depot",
        title: "Depot",
        subtitle: "Westpoort, Amsterdam",
        coordinate: Coordinate(latitude: 52.395, longitude: 4.818)
    )

    static let suggestions: [PlaceSuggestion] = [
        PlaceSuggestion(
            id: "ah",
            title: "Albert Heijn DC Zaandam",
            address: "Max Havelaarlaan 1, Zaandam",
            distanceMeters: 12_400,
            coordinate: Coordinate(latitude: 52.452, longitude: 4.813),
            source: .apple
        ),
        PlaceSuggestion(
            id: "kn",
            title: "Kuehne+Nagel Venlo",
            address: "Celsiusweg 40, Venlo",
            distanceMeters: 168_000,
            coordinate: Coordinate(latitude: 51.392, longitude: 6.148),
            source: .tomtom
        ),
        PlaceSuggestion(
            id: "bol",
            title: "bol.com fulfilment",
            address: "Mechie Trommelenweg 1, Waalwijk",
            distanceMeters: 142_000,
            coordinate: Coordinate(latitude: 51.687, longitude: 5.071),
            source: .tomtom
        )
    ]

    static func parkings(on route: PlannedRoute) -> [TruckPlace] {
        let shower = ParkingFacilities(
            shower: .yes, toilet: .yes, food: .yes, foodName: "Wegrestaurant",
            supervised: .yes, fee: .no, capacityHGV: 40, openingHours: "24/7",
            overnight: .yes, wifi: .yes, diesel: .yes, adblue: .yes
        )
        let plain = ParkingFacilities(shower: .no, toilet: .unknown, fee: .yes, overnight: .unknown, diesel: .unknown)
        let services = ParkingFacilities(shower: .unknown, toilet: .yes, food: .yes, foodName: "De Horn", fee: .unknown, diesel: .yes)
        let third = min(20, route.points.count - 1)
        let fourth = min(28, route.points.count - 1)
        return [
            TruckPlace(id: "p-douche", name: "Truckparking De Horn", kind: .parking, coordinate: route.points[third], facilities: shower),
            TruckPlace(id: "p-betaald", name: "Parking A9", kind: .parking, coordinate: route.points[min(15, route.points.count - 1)], facilities: plain),
            TruckPlace(id: "p-services", name: "Verzorgingsplaats", kind: .services, coordinate: route.points[fourth], facilities: services)
        ]
    }

    static var recents: [Place] {
        [
            destination,
            Place(id: "schiphol", title: "Schiphol", subtitle: "Luchthaven, Haarlemmermeer", coordinate: Coordinate(latitude: 52.3105, longitude: 4.7683)),
            Place(id: "ijmuiden", title: "IJmuiden", subtitle: "Sluis, Velsen", coordinate: Coordinate(latitude: 52.4615, longitude: 4.6100))
        ]
    }
}
