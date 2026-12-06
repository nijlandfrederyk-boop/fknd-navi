import Foundation

public struct RouteSummary: Equatable, Sendable {
    public var lengthMeters: Int
    public var travelTimeSeconds: Int
    public var trafficDelaySeconds: Int
    public var noTrafficTravelTimeSeconds: Int?

    public init(
        lengthMeters: Int,
        travelTimeSeconds: Int,
        trafficDelaySeconds: Int,
        noTrafficTravelTimeSeconds: Int? = nil
    ) {
        self.lengthMeters = lengthMeters
        self.travelTimeSeconds = travelTimeSeconds
        self.trafficDelaySeconds = trafficDelaySeconds
        self.noTrafficTravelTimeSeconds = noTrafficTravelTimeSeconds
    }
}

public struct GuidanceStep: Equatable, Sendable, Identifiable {
    public var id: Int
    public var offsetMeters: Double
    public var pointIndex: Int
    public var coordinate: Coordinate?
    public var maneuver: String
    public var message: String
    public var street: String?
    public var signpostText: String?
    public var roadNumbers: [String]
    public var exitNumber: String?
    public var towardsRoadName: String?

    public init(
        id: Int,
        offsetMeters: Double,
        pointIndex: Int,
        coordinate: Coordinate?,
        maneuver: String,
        message: String,
        street: String?,
        signpostText: String? = nil,
        roadNumbers: [String] = [],
        exitNumber: String? = nil,
        towardsRoadName: String? = nil
    ) {
        self.id = id
        self.offsetMeters = offsetMeters
        self.pointIndex = pointIndex
        self.coordinate = coordinate
        self.maneuver = maneuver
        self.message = message
        self.street = street
        self.signpostText = signpostText
        self.roadNumbers = roadNumbers
        self.exitNumber = exitNumber
        self.towardsRoadName = towardsRoadName
    }

    /// Road numbers and place names from the sign, such as "A2 Utrecht / Amsterdam".
    public var signLine: String? {
        SignpostFormatter.line(
            roadNumbers: roadNumbers,
            signpostText: signpostText,
            towardsRoadName: towardsRoadName
        )
    }

    public var exitLabel: String? {
        guard let exitNumber else { return nil }
        let trimmed = exitNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : "Afrit \(trimmed)"
    }
}

public struct LaneInfo: Equatable, Sendable {
    public var directions: [String]
    public var follow: String?

    public init(directions: [String], follow: String?) {
        self.directions = directions
        self.follow = follow
    }

    public var recommended: Bool {
        guard let follow else { return false }
        return !follow.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var displayDirection: String {
        if let follow, !follow.isEmpty { return follow }
        return directions.first ?? "STRAIGHT"
    }
}

public struct LaneSection: Equatable, Sendable {
    public var startIndex: Int
    public var endIndex: Int
    public var lanes: [LaneInfo]

    public init(startIndex: Int, endIndex: Int, lanes: [LaneInfo]) {
        self.startIndex = startIndex
        self.endIndex = endIndex
        self.lanes = lanes
    }
}

public enum SignpostFormatter {
    public static func line(roadNumbers: [String], signpostText: String?, towardsRoadName: String?) -> String? {
        let roads = roadNumbers
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var places: [String] = []
        for raw in [signpostText, towardsRoadName] {
            guard let raw else { continue }
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            if places.contains(where: { $0.caseInsensitiveCompare(text) == .orderedSame }) { continue }
            places.append(text)
        }
        let placeLine = places.joined(separator: " / ")
        if roads.isEmpty && placeLine.isEmpty { return nil }
        if roads.isEmpty { return placeLine }
        if placeLine.isEmpty { return roads.joined(separator: " / ") }
        return roads.joined(separator: " / ") + " " + placeLine
    }
}

public enum LaneArrow {
    public static func symbolName(_ direction: String) -> String {
        switch direction {
        case "SLIGHT_RIGHT": return "arrow.up.right"
        case "RIGHT", "SHARP_RIGHT": return "arrow.turn.up.right"
        case "RIGHT_U_TURN": return "arrow.uturn.right"
        case "SLIGHT_LEFT": return "arrow.up.left"
        case "LEFT", "SHARP_LEFT": return "arrow.turn.up.left"
        case "LEFT_U_TURN": return "arrow.uturn.left"
        default: return "arrow.up"
        }
    }
}

public struct SpeedSection: Equatable, Sendable {
    public var startIndex: Int
    public var endIndex: Int
    public var maxSpeedKmh: Int

    public init(startIndex: Int, endIndex: Int, maxSpeedKmh: Int) {
        self.startIndex = startIndex
        self.endIndex = endIndex
        self.maxSpeedKmh = maxSpeedKmh
    }
}

public struct PlannedRoute: Equatable, Sendable, Identifiable {
    public var id: String
    public var points: [Coordinate]
    public var cumulativeMeters: [Double]
    public var steps: [GuidanceStep]
    public var speedSections: [SpeedSection]
    public var laneSections: [LaneSection]
    public var summary: RouteSummary

    public init(
        id: String = "route",
        points: [Coordinate],
        steps: [GuidanceStep],
        speedSections: [SpeedSection],
        summary: RouteSummary,
        laneSections: [LaneSection] = []
    ) {
        self.id = id
        self.points = points
        self.cumulativeMeters = Geo.cumulative(points)
        self.steps = steps
        self.speedSections = speedSections
        self.laneSections = laneSections
        self.summary = summary
    }

    public var lengthMeters: Double {
        cumulativeMeters.last ?? Double(summary.lengthMeters)
    }

    public func remainingTravelSeconds(distanceAlongMeters: Double) -> Int {
        let length = lengthMeters
        guard length > 1 else { return summary.travelTimeSeconds }
        let fraction = min(1, max(0, distanceAlongMeters / length))
        return Int((Double(summary.travelTimeSeconds) * (1 - fraction)).rounded())
    }

    public func suffix(fromPointIndex index: Int) -> [Coordinate] {
        guard index >= 0, index < points.count else { return [] }
        return Array(points[index...])
    }
}

public enum RouteParseError: Error, Equatable {
    case noRoute
    case malformed
}

public enum RouteResponse {
    public static func parse(_ data: Data) throws -> PlannedRoute {
        guard let first = try parseAll(data).first else { throw RouteParseError.noRoute }
        return first
    }

    public static func parseAll(_ data: Data) throws -> [PlannedRoute] {
        let decoded: RawResponse
        do {
            decoded = try JSONDecoder().decode(RawResponse.self, from: data)
        } catch {
            throw RouteParseError.malformed
        }
        let routes = (decoded.routes ?? []).enumerated().compactMap { index, route in
            makeRoute(route, id: "route-\(index)")
        }
        if routes.isEmpty { throw RouteParseError.noRoute }
        return routes
    }

    private static func makeRoute(_ route: RawRoute, id: String) -> PlannedRoute? {
        let points = (route.legs ?? []).flatMap { $0.points ?? [] }.map {
            Coordinate(latitude: $0.latitude, longitude: $0.longitude)
        }
        guard points.count >= 2 else { return nil }
        let summary = route.summary
        let steps = (route.guidance?.instructions ?? []).map { instruction -> GuidanceStep in
            let index = instruction.pointIndex ?? 0
            let coordinate = instruction.point.map { Coordinate(latitude: $0.latitude, longitude: $0.longitude) }
            let maneuver = instruction.maneuver ?? ""
            let message = instruction.message?.trimmingCharacters(in: .whitespacesAndNewlines)
            let spoken = (message?.isEmpty == false) ? message! : ManeuverText.dutch(maneuver)
            return GuidanceStep(
                id: index,
                offsetMeters: instruction.routeOffsetInMeters ?? 0,
                pointIndex: index,
                coordinate: coordinate,
                maneuver: maneuver,
                message: spoken,
                street: instruction.street,
                signpostText: instruction.signpostText,
                roadNumbers: instruction.roadNumbers ?? [],
                exitNumber: instruction.exitNumber,
                towardsRoadName: instruction.towardsRoadName
            )
        }
        var limits: [SpeedSection] = []
        var lanes: [LaneSection] = []
        for section in route.sections ?? [] {
            if section.sectionType == "SPEED_LIMIT", let speed = section.maxSpeedLimitInKmh, speed > 0 {
                limits.append(SpeedSection(startIndex: section.startPointIndex, endIndex: section.endPointIndex, maxSpeedKmh: speed))
            }
            if section.sectionType == "LANES" {
                let infos = (section.lanes ?? []).compactMap { lane -> LaneInfo? in
                    let directions = (lane.directions ?? []).filter { !$0.isEmpty }
                    guard !directions.isEmpty || lane.follow != nil else { return nil }
                    return LaneInfo(directions: directions.isEmpty ? ["STRAIGHT"] : directions, follow: lane.follow)
                }
                if !infos.isEmpty {
                    lanes.append(LaneSection(startIndex: section.startPointIndex, endIndex: section.endPointIndex, lanes: infos))
                }
            }
        }
        return PlannedRoute(
            id: id,
            points: points,
            steps: steps.sorted { $0.offsetMeters < $1.offsetMeters },
            speedSections: limits,
            summary: RouteSummary(
                lengthMeters: summary?.lengthInMeters ?? Int(Geo.cumulative(points).last ?? 0),
                travelTimeSeconds: summary?.travelTimeInSeconds ?? 0,
                trafficDelaySeconds: summary?.trafficDelayInSeconds ?? 0,
                noTrafficTravelTimeSeconds: summary?.noTrafficTravelTimeInSeconds
            ),
            laneSections: lanes
        )
    }
}

private struct RawResponse: Decodable {
    var routes: [RawRoute]?
}

private struct RawRoute: Decodable {
    var summary: RawSummary?
    var legs: [RawLeg]?
    var sections: [RawSection]?
    var guidance: RawGuidance?
}

private struct RawSummary: Decodable {
    var lengthInMeters: Int?
    var travelTimeInSeconds: Int?
    var trafficDelayInSeconds: Int?
    var noTrafficTravelTimeInSeconds: Int?

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        lengthInMeters = try box.decodeFlexIntIfPresent(forKey: .lengthInMeters)
        travelTimeInSeconds = try box.decodeFlexIntIfPresent(forKey: .travelTimeInSeconds)
        trafficDelayInSeconds = try box.decodeFlexIntIfPresent(forKey: .trafficDelayInSeconds)
        noTrafficTravelTimeInSeconds = try box.decodeFlexIntIfPresent(forKey: .noTrafficTravelTimeInSeconds)
    }

    enum CodingKeys: String, CodingKey {
        case lengthInMeters, travelTimeInSeconds, trafficDelayInSeconds, noTrafficTravelTimeInSeconds
    }
}

private struct RawLeg: Decodable {
    var points: [RawPoint]?
}

private struct RawPoint: Decodable {
    var latitude: Double
    var longitude: Double
}

private struct RawSection: Decodable {
    var startPointIndex: Int
    var endPointIndex: Int
    var sectionType: String
    var maxSpeedLimitInKmh: Int?
    var lanes: [RawLane]?

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        startPointIndex = try box.decodeFlexInt(forKey: .startPointIndex)
        endPointIndex = try box.decodeFlexInt(forKey: .endPointIndex)
        sectionType = try box.decode(String.self, forKey: .sectionType)
        maxSpeedLimitInKmh = try box.decodeFlexIntIfPresent(forKey: .maxSpeedLimitInKmh)
        lanes = try box.decodeIfPresent([RawLane].self, forKey: .lanes)
    }

    enum CodingKeys: String, CodingKey {
        case startPointIndex, endPointIndex, sectionType, maxSpeedLimitInKmh, lanes
    }
}

private struct RawLane: Decodable {
    var directions: [String]?
    var follow: String?
}

private struct RawGuidance: Decodable {
    var instructions: [RawInstruction]?
}

private struct RawInstruction: Decodable {
    var routeOffsetInMeters: Double?
    var point: RawPoint?
    var pointIndex: Int?
    var street: String?
    var maneuver: String?
    var message: String?
    var signpostText: String?
    var roadNumbers: [String]?
    var exitNumber: String?
    var towardsRoadName: String?

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        routeOffsetInMeters = try box.decodeFlexDoubleIfPresent(forKey: .routeOffsetInMeters)
        point = try box.decodeIfPresent(RawPoint.self, forKey: .point)
        pointIndex = try box.decodeFlexIntIfPresent(forKey: .pointIndex)
        street = try box.decodeIfPresent(String.self, forKey: .street)
        maneuver = try box.decodeIfPresent(String.self, forKey: .maneuver)
        message = try box.decodeIfPresent(String.self, forKey: .message)
        signpostText = try box.decodeIfPresent(String.self, forKey: .signpostText)
        exitNumber = try box.decodeIfPresent(String.self, forKey: .exitNumber)
        towardsRoadName = try box.decodeIfPresent(String.self, forKey: .towardsRoadName)
        roadNumbers = try box.decodeIfPresent([FlexText].self, forKey: .roadNumbers)?.map(\.value).filter { !$0.isEmpty }
    }

    enum CodingKeys: String, CodingKey {
        case routeOffsetInMeters, point, pointIndex, street, maneuver, message
        case signpostText, roadNumbers, exitNumber, towardsRoadName
    }
}

private struct FlexText: Decodable {
    var value: String

    init(from decoder: Decoder) throws {
        let box = try decoder.singleValueContainer()
        if let text = try? box.decode(String.self) {
            value = text
            return
        }
        let object = try decoder.container(keyedBy: TextKey.self)
        value = try object.decodeIfPresent(String.self, forKey: .text) ?? ""
    }

    enum TextKey: String, CodingKey { case text }
}

extension KeyedDecodingContainer {
    func decodeFlexInt(forKey key: Key) throws -> Int {
        if let value = try? decode(Int.self, forKey: key) { return value }
        if let value = try? decode(Double.self, forKey: key) { return Int(value.rounded()) }
        throw DecodingError.dataCorruptedError(forKey: key, in: self, debugDescription: "int")
    }

    func decodeFlexIntIfPresent(forKey key: Key) throws -> Int? {
        guard contains(key) else { return nil }
        if try decodeNil(forKey: key) { return nil }
        return try decodeFlexInt(forKey: key)
    }

    func decodeFlexDoubleIfPresent(forKey key: Key) throws -> Double? {
        guard contains(key) else { return nil }
        if try decodeNil(forKey: key) { return nil }
        if let value = try? decode(Double.self, forKey: key) { return value }
        if let value = try? decode(Int.self, forKey: key) { return Double(value) }
        return nil
    }
}

public enum ManeuverText {
    public static func dutch(_ code: String) -> String {
        switch code {
        case "DEPART": return "Vertrek."
        case "STRAIGHT", "FOLLOW": return "Ga rechtdoor."
        case "KEEP_RIGHT": return "Houd rechts aan."
        case "KEEP_LEFT": return "Houd links aan."
        case "BEAR_RIGHT": return "Houd rechts aan."
        case "BEAR_LEFT": return "Houd links aan."
        case "TURN_RIGHT": return "Sla rechtsaf."
        case "TURN_LEFT": return "Sla linksaf."
        case "SHARP_RIGHT": return "Sla scherp rechtsaf."
        case "SHARP_LEFT": return "Sla scherp linksaf."
        case "MAKE_UTURN", "TRY_MAKE_UTURN": return "Keer om."
        case "ENTER_MOTORWAY", "ENTER_FREEWAY", "ENTER_HIGHWAY", "ENTRANCE_RAMP": return "Neem de oprit."
        case "TAKE_EXIT", "MOTORWAY_EXIT_RIGHT": return "Neem de afrit rechts."
        case "MOTORWAY_EXIT_LEFT": return "Neem de afrit links."
        case "ROUNDABOUT_CROSS", "ROUNDABOUT_RIGHT", "ROUNDABOUT_LEFT", "ROUNDABOUT_BACK": return "Op de rotonde, volg de afslag."
        case "TAKE_FERRY": return "Neem de veerboot."
        case "ARRIVE", "ARRIVE_LEFT", "ARRIVE_RIGHT": return "Je bent aangekomen."
        default: return "Volg de route."
        }
    }

    public static func symbolName(_ code: String) -> String {
        switch code {
        case "TURN_RIGHT", "SHARP_RIGHT", "BEAR_RIGHT", "MOTORWAY_EXIT_RIGHT": return "arrow.turn.up.right"
        case "TURN_LEFT", "SHARP_LEFT", "BEAR_LEFT", "MOTORWAY_EXIT_LEFT": return "arrow.turn.up.left"
        case "KEEP_RIGHT": return "arrow.up.right"
        case "KEEP_LEFT": return "arrow.up.left"
        case "MAKE_UTURN", "TRY_MAKE_UTURN": return "arrow.uturn.down"
        case "ROUNDABOUT_CROSS", "ROUNDABOUT_RIGHT", "ROUNDABOUT_LEFT", "ROUNDABOUT_BACK": return "arrow.triangle.turn.up.right.circle"
        case "ARRIVE", "ARRIVE_LEFT", "ARRIVE_RIGHT": return "flag.checkered"
        case "ENTER_MOTORWAY", "ENTER_FREEWAY", "ENTER_HIGHWAY", "ENTRANCE_RAMP": return "arrow.up.right"
        default: return "arrow.up"
        }
    }
}
