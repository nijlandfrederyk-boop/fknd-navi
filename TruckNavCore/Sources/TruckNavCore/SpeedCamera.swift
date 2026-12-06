import Foundation

public struct SpeedCamera: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case fixed
        case averageStart
        case averageEnd
        case redLight
    }

    public var id: String
    public var coordinate: Coordinate
    public var kind: Kind
    public var maxSpeedKmh: Int?
    public var directionDegrees: Double?

    public init(
        id: String,
        coordinate: Coordinate,
        kind: Kind,
        maxSpeedKmh: Int? = nil,
        directionDegrees: Double? = nil
    ) {
        self.id = id
        self.coordinate = coordinate
        self.kind = kind
        self.maxSpeedKmh = maxSpeedKmh
        self.directionDegrees = directionDegrees
    }

    public var dutchKind: String {
        switch kind {
        case .fixed: return "Flitser"
        case .averageStart: return "Trajectcontrole"
        case .averageEnd: return "Einde trajectcontrole"
        case .redLight: return "Roodlichtcamera"
        }
    }
}

public struct CameraApproach: Equatable, Sendable {
    public var camera: SpeedCamera
    public var distanceMeters: Double
    public var message: String

    public init(camera: SpeedCamera, distanceMeters: Double, message: String) {
        self.camera = camera
        self.distanceMeters = distanceMeters
        self.message = message
    }
}

public struct CameraBox: Equatable, Sendable {
    public var south: Double
    public var west: Double
    public var north: Double
    public var east: Double

    public init(south: Double, west: Double, north: Double, east: Double) {
        self.south = south
        self.west = west
        self.north = north
        self.east = east
    }

    public var latSpan: Double { north - south }
    public var lonSpan: Double { east - west }
}

public enum CameraCorridor {
    /// Box around the next stretch of the route, padded. Nil when the route is empty.
    public static func bbox(
        points: [Coordinate],
        cumulative: [Double],
        fromMeters: Double,
        lookaheadMeters: Double = 40_000,
        padMeters: Double = 2_000
    ) -> CameraBox? {
        guard points.count >= 2, cumulative.count == points.count else { return nil }
        let start = max(0, fromMeters)
        let end = start + lookaheadMeters
        var chosen: [Coordinate] = []
        for (index, point) in points.enumerated() where cumulative[index] >= start - 200 && cumulative[index] <= end {
            chosen.append(point)
        }
        if chosen.isEmpty, let last = points.last { chosen = [last] }
        guard let first = chosen.first else { return nil }
        var south = first.latitude
        var north = first.latitude
        var west = first.longitude
        var east = first.longitude
        for point in chosen {
            south = min(south, point.latitude)
            north = max(north, point.latitude)
            west = min(west, point.longitude)
            east = max(east, point.longitude)
        }
        let padLat = padMeters / 111_132
        let midLat = (south + north) * 0.5 * .pi / 180
        let padLon = padMeters / (111_320 * max(0.2, cos(midLat)))
        return CameraBox(
            south: south - padLat,
            west: west - padLon,
            north: north + padLat,
            east: east + padLon
        )
    }
}

public enum OverpassCameras {
    public static func query(_ box: CameraBox) -> String {
        let bbox = String(
            format: "%.5f,%.5f,%.5f,%.5f",
            locale: Locale(identifier: "en_US_POSIX"),
            box.south, box.west, box.north, box.east
        )
        return """
        [out:json][timeout:25];
        (
          node["highway"="speed_camera"](\(bbox));
          node["enforcement"~"^(maxspeed|average_speed|traffic_signals)$"](\(bbox));
          relation["type"="enforcement"]["enforcement"~"^(maxspeed|average_speed|traffic_signals)$"](\(bbox));
        );
        out geom;
        """
    }

    public static func parse(_ data: Data) throws -> [SpeedCamera] {
        let decoded: OverpassBody
        do {
            decoded = try JSONDecoder().decode(OverpassBody.self, from: data)
        } catch {
            throw RouteParseError.malformed
        }
        var cameras: [SpeedCamera] = []
        for element in decoded.elements ?? [] {
            let tags = element.tags ?? [:]
            let speed = parseMaxspeed(tags["maxspeed"])
            let direction = parseDirection(tags["direction"])
            if element.type == "node", let lat = element.lat, let lon = element.lon {
                guard let kind = nodeKind(tags: tags) else { continue }
                cameras.append(SpeedCamera(
                    id: "node/\(element.id)",
                    coordinate: Coordinate(latitude: lat, longitude: lon),
                    kind: kind,
                    maxSpeedKmh: speed,
                    directionDegrees: direction
                ))
            } else if element.type == "relation" {
                cameras.append(contentsOf: relationCameras(element, speed: speed, direction: direction))
            }
        }
        var seen = Set<String>()
        return cameras.filter { seen.insert($0.id).inserted }
    }

    static func nodeKind(tags: [String: String]) -> SpeedCamera.Kind? {
        let enforcement = tags["enforcement"] ?? ""
        if tags["highway"] == "speed_camera" { return .fixed }
        switch enforcement {
        case "average_speed": return .averageStart
        case "traffic_signals", "red_light": return .redLight
        case "maxspeed": return .fixed
        default: return nil
        }
    }

    static func relationCameras(_ element: OverpassElement, speed: Int?, direction: Double?) -> [SpeedCamera] {
        let enforcement = element.tags?["enforcement"] ?? ""
        let members = element.members ?? []
        func coordinate(_ member: OverpassMember) -> Coordinate? {
            if let lat = member.lat, let lon = member.lon {
                return Coordinate(latitude: lat, longitude: lon)
            }
            if let point = member.geometry?.first {
                return Coordinate(latitude: point.lat, longitude: point.lon)
            }
            return nil
        }
        var cameras: [SpeedCamera] = []
        for member in members {
            guard let coordinate = coordinate(member) else { continue }
            let role = member.role ?? ""
            let kind: SpeedCamera.Kind
            switch enforcement {
            case "average_speed":
                if role == "to" { kind = .averageEnd }
                else if role == "from" || role == "device" || role.isEmpty { kind = .averageStart }
                else { continue }
            case "traffic_signals", "red_light":
                kind = .redLight
            case "maxspeed":
                kind = .fixed
            default:
                continue
            }
            let ref = member.ref.map(String.init) ?? "\(coordinate.latitude)"
            cameras.append(SpeedCamera(
                id: "relation/\(element.id)/\(role)/\(ref)",
                coordinate: coordinate,
                kind: kind,
                maxSpeedKmh: speed,
                directionDegrees: direction
            ))
        }
        return cameras
    }

    public static func parseMaxspeed(_ raw: String?) -> Int? {
        guard var text = raw?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        if text == "none" || text == "signals" || text == "walk" { return nil }
        var unit = 1.0
        if text.hasSuffix("mph") {
            unit = 1.60934
            text = String(text.dropLast(3)).trimmingCharacters(in: .whitespaces)
        }
        let digits = text.prefix { $0.isNumber || $0 == "." }
        guard let value = Double(digits) else { return nil }
        let kmh = Int((value * unit).rounded())
        return (5...200).contains(kmh) ? kmh : nil
    }

    public static func parseDirection(_ raw: String?) -> Double? {
        guard let raw else { return nil }
        let first = raw.split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces).uppercased() } ?? ""
        let cardinals = ["N": 0.0, "NE": 45, "E": 90, "SE": 135, "S": 180, "SW": 225, "W": 270, "NW": 315]
        if let known = cardinals[first] { return known }
        return Double(first.replacingOccurrences(of: ",", with: "."))
    }
}

public enum CameraWarnings {
    public static func ahead(
        progress: RouteProgress,
        route: PlannedRoute,
        cameras: [SpeedCamera],
        enabled: Bool
    ) -> [CameraApproach] {
        guard enabled, !progress.offRoute else { return [] }
        let windowEnd = progress.distanceAlongMeters + 750
        var approaches: [CameraApproach] = []
        for camera in cameras {
            guard let hit = match(camera, route: route, fromMeters: progress.distanceAlongMeters - 30, toMeters: windowEnd) else { continue }
            let ahead = hit.along - progress.distanceAlongMeters
            guard ahead >= 25, ahead <= 700, hit.crossTrack <= 45 else { continue }
            guard Geo.directionMatches(camera: camera.directionDegrees, travel: hit.bearing) else { continue }
            let message = Announcements.cameraBanner(kind: camera.kind, distanceMeters: ahead, maxSpeedKmh: camera.maxSpeedKmh)
            approaches.append(CameraApproach(camera: camera, distanceMeters: ahead, message: message))
        }
        return approaches.sorted { $0.distanceMeters < $1.distanceMeters }
    }

    struct Match {
        var along: Double
        var crossTrack: Double
        var bearing: Double
    }

    static func match(_ camera: SpeedCamera, route: PlannedRoute, fromMeters: Double, toMeters: Double) -> Match? {
        let points = route.points
        let cumulative = route.cumulativeMeters
        guard points.count >= 2 else { return nil }
        var best: Match?
        for index in 0..<(points.count - 1) {
            let start = cumulative[index]
            let end = cumulative[index + 1]
            if end < fromMeters || start > toMeters { continue }
            let hit = Geo.project(camera.coordinate, segmentStart: points[index], segmentEnd: points[index + 1])
            let along = start + hit.along
            if along < fromMeters || along > toMeters { continue }
            if best == nil || hit.distance < best!.crossTrack {
                best = Match(along: along, crossTrack: hit.distance, bearing: Geo.bearing(points[index], points[index + 1]))
            }
        }
        return best
    }
}

private struct OverpassBody: Decodable {
    var elements: [OverpassElement]?
}

struct OverpassElement: Decodable {
    var type: String
    var id: Int64
    var lat: Double?
    var lon: Double?
    var tags: [String: String]?
    var members: [OverpassMember]?
}

struct OverpassMember: Decodable {
    var type: String?
    var ref: Int64?
    var role: String?
    var lat: Double?
    var lon: Double?
    var geometry: [OverpassPoint]?
}

struct OverpassPoint: Decodable {
    var lat: Double
    var lon: Double
}
