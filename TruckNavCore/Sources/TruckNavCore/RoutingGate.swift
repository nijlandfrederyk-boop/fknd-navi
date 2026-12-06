import Foundation

/// What the yellow route button shows. Alternatives that are already on screen can start at once.
public struct RoutingGate: Equatable, Sendable {
    public static let timeoutSeconds: TimeInterval = 15

    public var isRouting: Bool
    public var routesReady: Bool
    public var failure: String?

    public init(isRouting: Bool = false, routesReady: Bool = false, failure: String? = nil) {
        self.isRouting = isRouting
        self.routesReady = routesReady
        self.failure = failure
    }

    public var canStart: Bool { routesReady }

    public var startTitle: String {
        if routesReady { return "Start" }
        return isRouting ? "Route berekenen…" : "Start"
    }

    public static func timedOut(since start: Date, now: Date, limit: TimeInterval = timeoutSeconds) -> Bool {
        now.timeIntervalSince(start) >= limit
    }

    public mutating func begin() {
        isRouting = true
        failure = nil
    }

    /// Ends the spinner. A finished route stays startable even if a later refresh begins.
    public mutating func finished(success: Bool, message: String?) {
        isRouting = false
        if success {
            routesReady = true
            failure = nil
        } else if !routesReady {
            failure = message
        }
    }

    public mutating func cancel() {
        isRouting = false
    }
}

public enum PolylineDisplay {
    /// Fewer points for the map. The navigation geometry stays intact.
    public static func simplify(_ points: [Coordinate], minSpacing: Double = 40, maxCount: Int = 500) -> [Coordinate] {
        guard points.count > 2 else { return points }
        var kept: [Coordinate] = [points[0]]
        var last = points[0]
        for point in points.dropFirst().dropLast() {
            if Geo.meters(last, point) >= minSpacing {
                kept.append(point)
                last = point
            }
        }
        if let end = points.last, kept.last != end {
            kept.append(end)
        }
        guard kept.count > maxCount else { return kept }
        let step = Double(kept.count - 1) / Double(maxCount - 1)
        var sampled: [Coordinate] = []
        var cursor = 0.0
        while sampled.count < maxCount - 1 {
            let index = min(kept.count - 1, Int(cursor.rounded(.down)))
            sampled.append(kept[index])
            cursor += step
        }
        if let end = kept.last { sampled.append(end) }
        return sampled
    }
}
