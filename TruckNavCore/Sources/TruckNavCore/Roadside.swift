import Foundation

public enum FacilityState: String, Codable, Equatable, Sendable {
    case yes
    case no
    case unknown

    public var dutch: String {
        switch self {
        case .yes: return "Ja"
        case .no: return "Nee"
        case .unknown: return "Onbekend"
        }
    }

    public static func read(_ raw: String?) -> FacilityState {
        guard let raw else { return .unknown }
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "yes", "designated", "true", "1", "customers", "public", "wlan", "wifi":
            return .yes
        case "no", "none", "false", "0":
            return .no
        default:
            return .unknown
        }
    }
}

public struct ParkingFacilities: Codable, Equatable, Sendable {
    public var shower: FacilityState
    public var toilet: FacilityState
    public var food: FacilityState
    public var foodName: String?
    public var supervised: FacilityState
    public var fee: FacilityState
    public var capacityHGV: Int?
    public var openingHours: String?
    public var overnight: FacilityState
    public var wifi: FacilityState
    public var diesel: FacilityState
    public var adblue: FacilityState

    public init(
        shower: FacilityState = .unknown,
        toilet: FacilityState = .unknown,
        food: FacilityState = .unknown,
        foodName: String? = nil,
        supervised: FacilityState = .unknown,
        fee: FacilityState = .unknown,
        capacityHGV: Int? = nil,
        openingHours: String? = nil,
        overnight: FacilityState = .unknown,
        wifi: FacilityState = .unknown,
        diesel: FacilityState = .unknown,
        adblue: FacilityState = .unknown
    ) {
        self.shower = shower
        self.toilet = toilet
        self.food = food
        self.foodName = foodName
        self.supervised = supervised
        self.fee = fee
        self.capacityHGV = capacityHGV
        self.openingHours = openingHours
        self.overnight = overnight
        self.wifi = wifi
        self.diesel = diesel
        self.adblue = adblue
    }

    public static let unknown = ParkingFacilities()
}

public struct ParkingFilter: Codable, Equatable, Sendable {
    public var shower: Bool
    public var free: Bool
    public var supervised: Bool
    public var overnight: Bool

    public init(shower: Bool = false, free: Bool = false, supervised: Bool = false, overnight: Bool = false) {
        self.shower = shower
        self.free = free
        self.supervised = supervised
        self.overnight = overnight
    }

    public func allows(_ place: TruckPlace) -> Bool {
        if shower && place.facilities.shower != .yes { return false }
        if free && place.facilities.fee != .no { return false }
        if supervised && place.facilities.supervised != .yes { return false }
        if overnight && place.facilities.overnight != .yes { return false }
        return true
    }
}

public enum FacilityReader {
    /// Reads only tags that are present. A missing tag stays Onbekend.
    public static func read(_ tags: [String: String]) -> ParkingFacilities {
        var facilities = ParkingFacilities()
        facilities.shower = FacilityState.read(tags["shower"])
        facilities.toilet = FacilityState.read(tags["toilets"])
        facilities.supervised = firstKnown([tags["supervised"], tags["security"], tags["surveillance"], tags["manned"]])
        facilities.fee = fee(tags)
        facilities.overnight = firstKnown([tags["overnight"], tags["hgv:overnight"]])
        facilities.wifi = FacilityState.read(tags["internet_access"])
        facilities.diesel = firstKnown([tags["fuel:diesel"], tags["diesel"]])
        facilities.adblue = firstKnown([tags["fuel:adblue"], tags["adblue"]])
        if let hours = tags["opening_hours"]?.trimmingCharacters(in: .whitespacesAndNewlines), !hours.isEmpty {
            facilities.openingHours = hours
        }
        if let raw = tags["capacity:hgv"]?.trimmingCharacters(in: .whitespacesAndNewlines), let count = Int(raw), count >= 0 {
            facilities.capacityHGV = count
        }
        let amenity = tags["amenity"] ?? ""
        if amenity == "restaurant" || amenity == "fast_food" || FacilityState.read(tags["food"]) == .yes {
            facilities.food = .yes
        }
        if tags["highway"] == "services", let name = clean(tags["name"]) {
            facilities.food = .yes
            facilities.foodName = name
        } else if facilities.food == .yes {
            facilities.foodName = clean(tags["name"])
        }
        return facilities
    }

    /// A nearby element can turn Onbekend into Ja. It never invents Nee.
    public static func apply(nearby tags: [String: String], to facilities: inout ParkingFacilities) {
        let amenity = tags["amenity"] ?? ""
        if facilities.shower == .unknown && amenity == "shower" {
            facilities.shower = .yes
        }
        if facilities.food == .unknown && (amenity == "restaurant" || amenity == "fast_food") {
            facilities.food = .yes
            facilities.foodName = clean(tags["name"])
        }
        if facilities.diesel == .unknown && firstKnown([tags["fuel:diesel"], tags["diesel"]]) == .yes {
            facilities.diesel = .yes
        }
        if facilities.adblue == .unknown && firstKnown([tags["fuel:adblue"], tags["adblue"]]) == .yes {
            facilities.adblue = .yes
        }
        if facilities.toilet == .unknown && FacilityState.read(tags["toilets"]) == .yes {
            facilities.toilet = .yes
        }
    }

    static func fee(_ tags: [String: String]) -> FacilityState {
        if let fee = tags["fee"] {
            let state = FacilityState.read(fee)
            if state != .unknown { return state }
        }
        if let charge = tags["charge"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !charge.isEmpty {
            if charge == "no" || charge == "none" || charge == "0" { return .no }
            return .yes
        }
        return .unknown
    }

    static func firstKnown(_ values: [String?]) -> FacilityState {
        var sawUnknown = false
        for value in values {
            guard value != nil else { continue }
            let state = FacilityState.read(value)
            if state == .yes { return .yes }
            if state == .no { return .no }
            sawUnknown = true
        }
        return sawUnknown ? .unknown : .unknown
    }

    static func clean(_ text: String?) -> String? {
        guard let text else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

public struct TruckPlace: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case parking
        case services
        case fuel
    }

    public var id: String
    public var name: String
    public var kind: Kind
    public var coordinate: Coordinate
    public var facilities: ParkingFacilities

    public init(id: String, name: String, kind: Kind, coordinate: Coordinate, facilities: ParkingFacilities) {
        self.id = id
        self.name = name
        self.kind = kind
        self.coordinate = coordinate
        self.facilities = facilities
    }
}

public struct LowEmissionZone: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var coordinate: Coordinate

    public init(id: String, name: String, coordinate: Coordinate) {
        self.id = id
        self.name = name
        self.coordinate = coordinate
    }
}

public enum EmissionNotice {
    public static func message(zoneName: String, emission: EmissionClass) -> String? {
        guard emission.mayBeRestricted else { return nil }
        let name = zoneName.isEmpty ? "Milieuzone" : zoneName
        return "Milieuzone \(name). \(emission.dutchTitle) is mogelijk niet toegestaan. Alleen ter informatie, de route verandert niet."
    }
}

public struct RouteMark: Equatable, Identifiable, Sendable {
    public enum Kind: String, Equatable, Sendable {
        case jam
        case camera
        case parking
        case closure
    }

    public var id: String
    public var kind: Kind
    /// 0 is the truck, 1 is the destination.
    public var fraction: Double

    public init(id: String, kind: Kind, fraction: Double) {
        self.id = id
        self.kind = kind
        self.fraction = fraction
    }
}

public enum RouteBarLayout {
    public static func marks(
        route: PlannedRoute,
        progressMeters: Double,
        events: [TrafficEvent],
        cameras: [SpeedCamera],
        parkings: [TruckPlace]
    ) -> [RouteMark] {
        guard route.points.count >= 2 else { return [] }
        var marks: [RouteMark] = []
        for event in events {
            guard let fraction = fraction(of: event.pin, route: route, progressMeters: progressMeters, maxOffset: 2_500) else { continue }
            let kind: RouteMark.Kind
            switch event.kind {
            case .closure: kind = .closure
            case .congestion, .accident, .roadworks, .obstruction, .bridge: kind = .jam
            default: continue
            }
            marks.append(RouteMark(id: "e-\(event.id)", kind: kind, fraction: fraction))
        }
        for camera in cameras {
            guard let fraction = fraction(of: camera.coordinate, route: route, progressMeters: progressMeters, maxOffset: 80) else { continue }
            marks.append(RouteMark(id: "c-\(camera.id)", kind: .camera, fraction: fraction))
        }
        for place in parkings {
            guard let fraction = fraction(of: place.coordinate, route: route, progressMeters: progressMeters, maxOffset: 2_000) else { continue }
            marks.append(RouteMark(id: "p-\(place.id)", kind: .parking, fraction: fraction))
        }
        return Array(marks.sorted { $0.fraction < $1.fraction }.prefix(10))
    }

    static func fraction(of point: Coordinate, route: PlannedRoute, progressMeters: Double, maxOffset: Double) -> Double? {
        let hit = Geo.project(point, onto: route.points, cumulative: route.cumulativeMeters)
        guard hit.distance <= maxOffset else { return nil }
        let span = max(1, route.lengthMeters - progressMeters)
        guard hit.along >= progressMeters - 30 else { return nil }
        return min(1, max(0, (hit.along - progressMeters) / span))
    }
}

public enum PlaceReach {
    public static func showerCount(
        places: [TruckPlace],
        route: PlannedRoute?,
        progressMeters: Double,
        origin: Coordinate?,
        horizonMeters: Double
    ) -> Int {
        within(places: places, route: route, progressMeters: progressMeters, origin: origin, horizonMeters: horizonMeters)
            .filter { $0.facilities.shower == .yes }
            .count
    }

    public static func within(
        places: [TruckPlace],
        route: PlannedRoute?,
        progressMeters: Double,
        origin: Coordinate?,
        horizonMeters: Double
    ) -> [TruckPlace] {
        places.filter { place in
            guard let meters = aheadMeters(place.coordinate, route: route, progressMeters: progressMeters, origin: origin) else { return false }
            return meters <= horizonMeters
        }
    }

    public static func aheadMeters(_ point: Coordinate, route: PlannedRoute?, progressMeters: Double, origin: Coordinate?) -> Double? {
        if let route, route.points.count >= 2 {
            let hit = Geo.project(point, onto: route.points, cumulative: route.cumulativeMeters)
            if hit.distance <= 3_000, hit.along >= progressMeters - 40 {
                return hit.along - progressMeters
            }
        }
        guard let origin else { return nil }
        return Geo.meters(origin, point)
    }
}

public struct ParsedRoadside: Equatable, Sendable {
    public var places: [TruckPlace]
    public var zones: [LowEmissionZone]

    public init(places: [TruckPlace], zones: [LowEmissionZone]) {
        self.places = places
        self.zones = zones
    }
}

public enum OverpassPlaces {
    public static func query(_ box: CameraBox) -> String {
        let bbox = String(
            format: "%.5f,%.5f,%.5f,%.5f",
            locale: Locale(identifier: "en_US_POSIX"),
            box.south, box.west, box.north, box.east
        )
        return """
        [out:json][timeout:25];
        (
          node["amenity"="parking"]["hgv"~"^(yes|designated)$"](\(bbox));
          way["amenity"="parking"]["hgv"~"^(yes|designated)$"](\(bbox));
          node["highway"="services"](\(bbox));
          way["highway"="services"](\(bbox));
          node["highway"="truck_stop"](\(bbox));
          way["highway"="truck_stop"](\(bbox));
          node["amenity"="fuel"]["hgv"="yes"](\(bbox));
          way["amenity"="fuel"]["hgv"="yes"](\(bbox));
          node["amenity"="shower"](\(bbox));
          node["amenity"~"^(restaurant|fast_food)$"](\(bbox));
          node["fuel:diesel"="yes"](\(bbox));
          node["fuel:adblue"="yes"](\(bbox));
          way["boundary"="low_emission_zone"](\(bbox));
          relation["boundary"="low_emission_zone"](\(bbox));
        );
        out center tags;
        """
    }

    public static func parse(_ data: Data) throws -> ParsedRoadside {
        let decoded: Body
        do {
            decoded = try JSONDecoder().decode(Body.self, from: data)
        } catch {
            throw RouteParseError.malformed
        }
        var places: [TruckPlace] = []
        var neighbors: [(Coordinate, [String: String])] = []
        var zones: [LowEmissionZone] = []
        for element in decoded.elements ?? [] {
            let tags = element.tags ?? [:]
            guard let coordinate = element.coordinate else { continue }
            if tags["boundary"] == "low_emission_zone" {
                let name = tags["name"]?.trimmingCharacters(in: .whitespacesAndNewlines)
                zones.append(LowEmissionZone(
                    id: "\(element.type)/\(element.id)",
                    name: (name?.isEmpty == false ? name! : "Milieuzone"),
                    coordinate: coordinate
                ))
                continue
            }
            if let place = makePlace(element, tags: tags, coordinate: coordinate) {
                places.append(place)
            } else if isNeighbor(tags) {
                neighbors.append((coordinate, tags))
            }
        }
        for index in places.indices {
            for neighbor in neighbors where Geo.meters(places[index].coordinate, neighbor.0) <= 250 {
                FacilityReader.apply(nearby: neighbor.1, to: &places[index].facilities)
            }
        }
        return ParsedRoadside(places: places, zones: zones)
    }

    static func makePlace(_ element: Element, tags: [String: String], coordinate: Coordinate) -> TruckPlace? {
        let amenity = tags["amenity"] ?? ""
        let highway = tags["highway"] ?? ""
        let hgv = (tags["hgv"] ?? "").lowercased()
        let truckFuel = amenity == "fuel" && hgv == "yes"
        let truckParking = amenity == "parking" && (hgv == "yes" || hgv == "designated")
        let services = highway == "services" || highway == "truck_stop"
        guard truckFuel || truckParking || services else { return nil }
        let kind: TruckPlace.Kind = truckFuel ? .fuel : (services ? .services : .parking)
        let fallback: String
        switch kind {
        case .fuel: fallback = "Tankstation"
        case .services: fallback = "Verzorgingsplaats"
        case .parking: fallback = "Truckparking"
        }
        let name = tags["name"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        return TruckPlace(
            id: "\(element.type)/\(element.id)",
            name: (name?.isEmpty == false ? name! : fallback),
            kind: kind,
            coordinate: coordinate,
            facilities: FacilityReader.read(tags)
        )
    }

    static func isNeighbor(_ tags: [String: String]) -> Bool {
        let amenity = tags["amenity"] ?? ""
        if amenity == "shower" || amenity == "restaurant" || amenity == "fast_food" { return true }
        if tags["fuel:diesel"] == "yes" || tags["fuel:adblue"] == "yes" { return true }
        return false
    }

    struct Body: Decodable { var elements: [Element]? }

    struct Element: Decodable {
        var type: String
        var id: Int
        var lat: Double?
        var lon: Double?
        var center: Center?
        var tags: [String: String]?

        var coordinate: Coordinate? {
            if let lat, let lon { return Coordinate(latitude: lat, longitude: lon) }
            if let center { return Coordinate(latitude: center.lat, longitude: center.lon) }
            return nil
        }
    }

    struct Center: Decodable {
        var lat: Double
        var lon: Double
    }
}

public enum MapTile {
    public static let size = 0.5

    /// Netherlands, Belgium and Germany, with a little margin.
    public static func coversBeneluxOrGermany(_ coordinate: Coordinate) -> Bool {
        (47.2...55.2).contains(coordinate.latitude) && (2.4...15.2).contains(coordinate.longitude)
    }

    public static func key(for coordinate: Coordinate) -> String {
        let lat = (coordinate.latitude / size).rounded(.down) * size
        let lon = (coordinate.longitude / size).rounded(.down) * size
        let loc = Locale(identifier: "en_US_POSIX")
        return String(format: "%.1f,%.1f", locale: loc, lat, lon)
    }

    public static func box(for key: String) -> CameraBox? {
        let parts = key.split(separator: ",")
        guard parts.count == 2, let lat = Double(parts[0]), let lon = Double(parts[1]) else { return nil }
        return CameraBox(south: lat, west: lon, north: lat + size, east: lon + size)
    }
}

public struct AheadNotice: Equatable, Sendable {
    public var id: String
    public var text: String
    public var distanceMeters: Double

    public init(id: String, text: String, distanceMeters: Double) {
        self.id = id
        self.text = text
        self.distanceMeters = distanceMeters
    }
}

public enum TrafficAhead {
    public static func next(progress: RouteProgress, route: PlannedRoute, events: [TrafficEvent]) -> AheadNotice? {
        var best: AheadNotice?
        for event in events {
            guard event.kind == .closure || event.kind == .roadworks else { continue }
            let hit = Geo.project(event.pin, onto: route.points, cumulative: route.cumulativeMeters)
            guard hit.distance <= 80 else { continue }
            let ahead = hit.along - progress.distanceAlongMeters
            guard ahead >= 40, ahead <= 2_000 else { continue }
            if best == nil || ahead < best!.distanceMeters {
                let detail = event.detail?.trimmingCharacters(in: .whitespacesAndNewlines)
                let text = (detail?.isEmpty == false) ? "\(event.title). \(detail!)" : event.title
                best = AheadNotice(id: event.id, text: text, distanceMeters: ahead)
            }
        }
        return best
    }
}

public enum Daylight {
    public static func isNight(at date: Date, coordinate: Coordinate?) -> Bool {
        let latitude = coordinate?.latitude ?? 52.37
        let longitude = coordinate?.longitude ?? 4.89
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let year = calendar.component(.year, from: date)
        let month = calendar.component(.month, from: date)
        let day = calendar.component(.day, from: date)
        let hour = Double(calendar.component(.hour, from: date))
            + Double(calendar.component(.minute, from: date)) / 60
            + Double(calendar.component(.second, from: date)) / 3600
        var y = Double(year)
        var m = Double(month)
        if m <= 2 { y -= 1; m += 12 }
        let a = floor(y / 100)
        let b = 2 - a + floor(a / 4)
        let jd = floor(365.25 * (y + 4716)) + floor(30.6001 * (m + 1)) + Double(day) + b - 1524.5
        let n = jd - 2451545.0 + hour / 24
        let g = (357.529 + 0.98560028 * n) * .pi / 180
        var q = 280.459 + 0.98564736 * n
        q = q.truncatingRemainder(dividingBy: 360)
        if q < 0 { q += 360 }
        var sun = q + 1.915 * sin(g) + 0.020 * sin(2 * g)
        sun = sun.truncatingRemainder(dividingBy: 360)
        let lambda = sun * .pi / 180
        let epsilon = 23.439 * .pi / 180
        let dec = asin(sin(epsilon) * sin(lambda))
        var gmst = 18.697374558 + 24.06570982441908 * n
        gmst = gmst.truncatingRemainder(dividingBy: 24)
        if gmst < 0 { gmst += 24 }
        var lst = gmst + longitude / 15
        lst = lst.truncatingRemainder(dividingBy: 24)
        if lst < 0 { lst += 24 }
        let ha = (lst - 12) * 15 * .pi / 180
        let lat = latitude * .pi / 180
        let sinAlt = sin(lat) * sin(dec) + cos(lat) * cos(dec) * cos(ha)
        return asin(min(1, max(-1, sinAlt))) * 180 / .pi < -0.8
    }
}
