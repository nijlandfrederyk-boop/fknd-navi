import Foundation

public struct RouteProgress: Equatable, Sendable {
    public var pointIndex: Int
    public var distanceAlongMeters: Double
    public var distanceToRouteMeters: Double
    public var distanceRemainingMeters: Double
    public var nextStep: GuidanceStep?
    public var distanceToNextStepMeters: Double?
    public var speedLimitKmh: Int?
    public var offRoute: Bool

    public init(
        pointIndex: Int,
        distanceAlongMeters: Double,
        distanceToRouteMeters: Double,
        distanceRemainingMeters: Double,
        nextStep: GuidanceStep?,
        distanceToNextStepMeters: Double?,
        speedLimitKmh: Int?,
        offRoute: Bool
    ) {
        self.pointIndex = pointIndex
        self.distanceAlongMeters = distanceAlongMeters
        self.distanceToRouteMeters = distanceToRouteMeters
        self.distanceRemainingMeters = distanceRemainingMeters
        self.nextStep = nextStep
        self.distanceToNextStepMeters = distanceToNextStepMeters
        self.speedLimitKmh = speedLimitKmh
        self.offRoute = offRoute
    }
}

public enum RouteProgressor {
    public static let offRouteMeters = 65.0

    public static func progress(
        location: Coordinate,
        route: PlannedRoute,
        horizontalAccuracy: Double
    ) -> RouteProgress {
        let hit = Geo.project(location, onto: route.points, cumulative: route.cumulativeMeters)
        let remaining = max(0, route.lengthMeters - hit.along)
        let next = route.steps.first { $0.offsetMeters > hit.along + 20 }
        let distanceToNext = next.map { max(0, $0.offsetMeters - hit.along) }
        let limit = route.speedSections.first { hit.index >= $0.startIndex && hit.index <= $0.endIndex }?.maxSpeedKmh
        let accurate = horizontalAccuracy >= 0 && horizontalAccuracy <= 40
        let off = accurate && hit.distance > offRouteMeters
        return RouteProgress(
            pointIndex: hit.index,
            distanceAlongMeters: hit.along,
            distanceToRouteMeters: hit.distance,
            distanceRemainingMeters: remaining,
            nextStep: next,
            distanceToNextStepMeters: distanceToNext,
            speedLimitKmh: limit,
            offRoute: off
        )
    }
}

public enum RouteRefreshDecision: Equatable, Sendable {
    case keep
    case updateQuietly
    case reroute
}

public enum RouteRefresh {
    /// `forced` is an off-route recalculation and always replaces the route.
    /// A quiet update is the same roads with a new ETA. A reroute is a different path.
    public static func decide(
        currentSuffix: [Coordinate],
        proposed: PlannedRoute,
        forced: Bool
    ) -> RouteRefreshDecision {
        guard proposed.points.count >= 2 else { return .keep }
        if forced { return .reroute }
        if diverges(suffix: currentSuffix, proposed: proposed.points) { return .reroute }
        return .updateQuietly
    }

    /// An alternative that leaves the current road and saves at least five minutes.
    /// The caller must not apply it until the driver accepts.
    public static func fasterOffer(
        currentRemainingSeconds: Int,
        currentSuffix: [Coordinate],
        candidates: [PlannedRoute]
    ) -> FasterRouteOffer? {
        var best: FasterRouteOffer?
        for candidate in candidates where candidate.points.count >= 2 {
            if !diverges(suffix: currentSuffix, proposed: candidate.points) { continue }
            let saved = currentRemainingSeconds - candidate.summary.travelTimeSeconds
            guard saved >= FasterRouteOffer.minimumSavingSeconds else { continue }
            if best == nil || saved > best!.savedSeconds {
                best = FasterRouteOffer(savedSeconds: saved, route: candidate)
            }
        }
        return best
    }

    static func diverges(suffix: [Coordinate], proposed: [Coordinate]) -> Bool {
        guard suffix.count >= 2, proposed.count >= 2 else { return false }
        let samples = sample(proposed, count: 8)
        guard !samples.isEmpty else { return false }
        let cumulative = Geo.cumulative(suffix)
        var far = 0
        for point in samples {
            let distance = Geo.project(point, onto: suffix, cumulative: cumulative).distance
            if distance > 300 { far += 1 }
        }
        return Double(far) / Double(samples.count) >= 0.4
    }

    static func sample(_ points: [Coordinate], count: Int) -> [Coordinate] {
        guard points.count > 2 else { return points }
        let take = min(count, points.count)
        var chosen: [Coordinate] = []
        for index in 0..<take {
            let position = Int((Double(index) * Double(points.count - 1) / Double(take - 1)).rounded())
            chosen.append(points[min(position, points.count - 1)])
        }
        return chosen
    }
}

public struct FasterRouteOffer: Equatable, Sendable {
    public static let minimumSavingSeconds = 300

    public var savedSeconds: Int
    public var route: PlannedRoute

    public init(savedSeconds: Int, route: PlannedRoute) {
        self.savedSeconds = savedSeconds
        self.route = route
    }

    public var savedMinutes: Int {
        max(1, Int((Double(savedSeconds) / 60).rounded()))
    }
}

public enum RouteChoiceLabel {
    public static func titles(for routes: [PlannedRoute]) -> [String] {
        guard !routes.isEmpty else { return [] }
        let fastest = indexOfMin(routes) { $0.summary.travelTimeSeconds }
        let shortest = indexOfMin(routes) { $0.summary.lengthMeters }
        let calmest = indexOfMin(routes) { $0.summary.trafficDelaySeconds }
        return routes.indices.map { index in
            var names: [String] = []
            if index == fastest { names.append("Snelste") }
            if index == shortest { names.append("Kortste") }
            if index == calmest { names.append("Minste vertraging") }
            if names.isEmpty { names.append("Alternatief") }
            return names.joined(separator: " · ")
        }
    }

    public static func fastestIndex(_ routes: [PlannedRoute]) -> Int {
        guard !routes.isEmpty else { return 0 }
        return indexOfMin(routes) { $0.summary.travelTimeSeconds }
    }

    private static func indexOfMin(_ routes: [PlannedRoute], _ value: (PlannedRoute) -> Int) -> Int {
        var best = 0
        for index in routes.indices where value(routes[index]) < value(routes[best]) {
            best = index
        }
        return best
    }
}

public enum LaneGuidance {
    /// Lanes for the upcoming maneuver, when TomTom sent a lane section close to it.
    public static func lanes(route: PlannedRoute, progress: RouteProgress) -> [LaneInfo] {
        guard let step = progress.nextStep else { return [] }
        guard (progress.distanceToNextStepMeters ?? 9_999) <= 1_500 else { return [] }
        let target = step.pointIndex
        guard let match = route.laneSections.min(by: { abs($0.endIndex - target) < abs($1.endIndex - target) }) else {
            return []
        }
        let nearManeuver = abs(match.endIndex - target) <= 4
        let underTheWheels = progress.pointIndex >= match.startIndex && progress.pointIndex <= match.endIndex
        guard nearManeuver || underTheWheels else { return [] }
        return match.lanes
    }
}

public enum SpeedPolicy {
    public static let overLimitToleranceKmh = 3.0

    public static func applicable(roadLimit: Int?, truckMax: Int) -> Int? {
        switch roadLimit {
        case let limit? where limit > 0:
            return min(limit, truckMax)
        default:
            return truckMax > 0 ? truckMax : nil
        }
    }

    public static func isOver(speedKmh: Double, applicable: Int?) -> Bool {
        guard let applicable, applicable > 0 else { return false }
        return speedKmh > Double(applicable) + overLimitToleranceKmh
    }
}

public enum SpeedSmooth {
    public static func next(previous: Double?, sample: Double) -> Double {
        guard sample >= 0 else { return previous ?? 0 }
        guard let previous else { return sample }
        return previous * 0.65 + sample * 0.35
    }
}

public enum DriveCamera {
    public static let pitchDegrees = 55.0

    /// Farther camera as speed rises, so the road ahead stays in view.
    public static func distanceMeters(speedKmh: Double) -> Double {
        let speed = min(130, max(0, speedKmh))
        return 700 + speed * 16
    }
}

public struct SpokenCue: Equatable, Sendable {
    public var key: String
    public var text: String

    public init(key: String, text: String) {
        self.key = key
        self.text = text
    }
}

public enum Announcements {
    public static let maneuverBands = [1000, 300, 40]
    public static let cameraBands = [500, 200]
    public static let trafficBands = [1000, 300]

    public static func distancePhrase(_ meters: Double) -> String {
        if meters >= 950 {
            let kilometers = max(1, Int((meters / 1000).rounded()))
            return kilometers == 1 ? "1 kilometer" : "\(kilometers) kilometer"
        }
        let rounded = max(10, Int((meters / 10).rounded() * 10))
        return "\(rounded) meter"
    }

    public static func maneuver(
        identity: String,
        distanceMeters: Double,
        message: String,
        signLine: String? = nil,
        laneHint: String? = nil,
        already: Set<String>
    ) -> (cue: SpokenCue, mark: Set<String>)? {
        due(bands: maneuverBands, distanceMeters: distanceMeters, already: already, prefix: "m-\(identity)") { band in
            compose(band: band, message: message, signLine: signLine, laneHint: laneHint)
        }
    }

    public static func lanePhrase(_ lanes: [LaneInfo]) -> String? {
        let recommended = lanes.filter(\.recommended)
        guard !recommended.isEmpty else { return nil }
        if recommended.count > 1 { return "Volg de aangegeven rijstroken." }
        switch recommended[0].displayDirection {
        case "SLIGHT_RIGHT", "RIGHT", "SHARP_RIGHT", "RIGHT_U_TURN":
            return "Volg de rechter rijstrook."
        case "SLIGHT_LEFT", "LEFT", "SHARP_LEFT", "LEFT_U_TURN":
            return "Volg de linker rijstrook."
        default:
            return "Volg de middelste rijstrook."
        }
    }

    public static func traffic(
        identity: String,
        distanceMeters: Double,
        message: String,
        already: Set<String>
    ) -> (cue: SpokenCue, mark: Set<String>)? {
        due(bands: trafficBands, distanceMeters: distanceMeters, already: already, prefix: "t-\(identity)") { band in
            "Over \(distancePhrase(Double(band))). \(message)"
        }
    }

    static func compose(band: Int, message: String, signLine: String?, laneHint: String?) -> String {
        let lead = band == maneuverBands.min() ? "Nu." : "Over \(distancePhrase(Double(band)))."
        var parts = [lead, message]
        if let signLine {
            let trimmed = signLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { parts.append(trimmed) }
        }
        if let laneHint {
            let trimmed = laneHint.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { parts.append(trimmed) }
        }
        return parts.map(ended).joined(separator: " ")
    }

    static func ended(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasSuffix(".") || trimmed.hasSuffix("!") || trimmed.hasSuffix("?") { return trimmed }
        return trimmed + "."
    }

    public static func camera(
        cameraID: String,
        kind: SpeedCamera.Kind,
        distanceMeters: Double,
        maxSpeedKmh: Int?,
        already: Set<String>
    ) -> (cue: SpokenCue, mark: Set<String>)? {
        due(bands: cameraBands, distanceMeters: distanceMeters, already: already, prefix: "c-\(cameraID)") { band in
            cameraSentence(kind: kind, distanceMeters: Double(band), maxSpeedKmh: maxSpeedKmh)
        }
    }

    public static func cameraBanner(kind: SpeedCamera.Kind, distanceMeters: Double, maxSpeedKmh: Int?) -> String {
        cameraSentence(kind: kind, distanceMeters: distanceMeters, maxSpeedKmh: maxSpeedKmh)
    }

    static func cameraSentence(kind: SpeedCamera.Kind, distanceMeters: Double, maxSpeedKmh: Int?) -> String {
        let distance = distancePhrase(distanceMeters)
        switch kind {
        case .fixed:
            var text = "Flitser over \(distance)."
            if let maxSpeedKmh { text += " Maximum \(maxSpeedKmh) kilometer per uur." }
            return text
        case .averageStart:
            var text = "Trajectcontrole begint over \(distance)."
            if let maxSpeedKmh { text += " Maximum \(maxSpeedKmh) kilometer per uur." }
            return text
        case .averageEnd:
            return "Einde van de trajectcontrole over \(distance)."
        case .redLight:
            return "Roodlichtcamera over \(distance)."
        }
    }

    static func due(
        bands: [Int],
        distanceMeters: Double,
        already: Set<String>,
        prefix: String,
        text: (Int) -> String
    ) -> (cue: SpokenCue, mark: Set<String>)? {
        let crossed = bands.filter { distanceMeters <= Double($0) }
        guard let band = crossed.min() else { return nil }
        let key = "\(prefix)-\(band)"
        if already.contains(key) { return nil }
        var mark = already
        for item in bands where item >= band {
            mark.insert("\(prefix)-\(item)")
        }
        return (SpokenCue(key: key, text: text(band)), mark)
    }
}
