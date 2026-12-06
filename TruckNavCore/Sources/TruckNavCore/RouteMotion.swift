import Foundation

public struct MotionSnapshot: Equatable, Sendable {
    public var coordinate: Coordinate
    public var heading: Double
    public var alongMeters: Double
    public var snapped: Bool

    public init(coordinate: Coordinate, heading: Double, alongMeters: Double, snapped: Bool) {
        self.coordinate = coordinate
        self.heading = heading
        self.alongMeters = alongMeters
        self.snapped = snapped
    }
}

/// Critically damped follow of the route. A new GPS fix only moves the target.
/// The shown position and heading catch up over about a second and never jump.
public struct RouteMotion: Equatable, Sendable {
    public static let snapMeters = 30.0
    public static let stopKmh = 1.0
    /// Higher follows tighter. About 6 settles a correction in under a second.
    public static let omega = 6.0

    public private(set) var hasFix = false
    private var alongMeters = 0.0
    private var alongRate = 0.0
    private var heading = 0.0
    private var headingRate = 0.0
    private var speedMps = 0.0
    private var snapped = false
    private var coordinate: Coordinate?
    private var anchorAlong = 0.0
    private var anchorDate: Date?
    private var rawCoordinate: Coordinate?
    private var rawRateLat = 0.0
    private var rawRateLon = 0.0
    private var course: Double?
    private var segmentHint = 0
    private var lastFrame: Date?

    public init() {}

    public mutating func ingest(
        coordinate: Coordinate,
        speedKmh: Double,
        courseDegrees: Double?,
        route: [Coordinate],
        cumulative: [Double],
        now: Date
    ) {
        if let courseDegrees { course = courseDegrees }
        let moving = speedKmh >= Self.stopKmh
        guard moving else {
            speedMps = 0
            alongRate = 0
            if !hasFix {
                self.coordinate = coordinate
                heading = courseDegrees ?? heading
                hasFix = true
            }
            return
        }
        speedMps = speedKmh / 3.6
        let hit = route.count >= 2 ? Geo.project(coordinate, onto: route, cumulative: cumulative) : nil
        if let hit, hit.distance <= Self.snapMeters {
            snapped = true
            rawCoordinate = nil
            anchorAlong = hit.along
            anchorDate = now
            if !hasFix {
                alongMeters = hit.along
                alongRate = speedMps
                if let placed = Geo.point(along: hit.along, points: route, cumulative: cumulative) {
                    self.coordinate = placed.coordinate
                    heading = courseDegrees ?? placed.bearing
                    segmentHint = placed.index
                } else {
                    self.coordinate = coordinate
                }
                hasFix = true
            }
        } else {
            snapped = false
            rawCoordinate = coordinate
            anchorDate = now
            if !hasFix {
                self.coordinate = coordinate
                heading = courseDegrees ?? 0
                hasFix = true
            }
        }
    }

    public mutating func noteHeading(_ degrees: Double) {
        if course == nil { course = degrees }
    }

    public mutating func frame(route: [Coordinate], cumulative: [Double], now: Date) -> MotionSnapshot? {
        guard hasFix, coordinate != nil else { return nil }
        let dt = min(1.0 / 20.0, max(0, now.timeIntervalSince(lastFrame ?? now)))
        lastFrame = now
        if speedMps * 3.6 < Self.stopKmh {
            alongRate = 0
            headingRate = 0
            return snapshot()
        }
        if snapped, route.count >= 2 {
            let ideal = idealAlong(now: now, length: cumulative.last ?? 0)
            let previous = alongMeters
            stepAlong(toward: ideal, dt: dt)
            if alongMeters < previous { alongMeters = previous }
            if let placed = Geo.point(along: alongMeters, points: route, cumulative: cumulative, hint: segmentHint) {
                coordinate = placed.coordinate
                segmentHint = placed.index
                stepHeading(toward: course ?? placed.bearing, dt: dt)
            }
        } else if let raw = rawCoordinate {
            let predicted = predictedRaw(now: now, fallback: raw)
            stepRaw(toward: predicted, dt: dt)
            if let course { stepHeading(toward: course, dt: dt) }
        }
        return snapshot()
    }

    /// One critically damped step. `targetRate` is feed-forward velocity so a steady
    /// speed stays on the dead-reckoned position. Exposed so tests can show a correction is not a jump.
    public static func damp(value: Double, rate: Double, target: Double, dt: TimeInterval, omega: Double = omega, targetRate: Double = 0) -> (Double, Double) {
        guard dt > 0 else { return (value, rate) }
        let error = target - value
        let nextRate = rate + (omega * omega * error + 2 * omega * (targetRate - rate)) * dt
        return (value + nextRate * dt, nextRate)
    }

    public static func smoothHeading(current: Double, target: Double, dt: TimeInterval, tau: Double = 0.28) -> Double {
        guard dt > 0 else { return current }
        let fraction = 1 - exp(-dt / tau)
        return Geo.lerpAngle(from: current, to: target, fraction: fraction)
    }

    private mutating func stepAlong(toward ideal: Double, dt: TimeInterval) {
        let stepped = Self.damp(value: alongMeters, rate: alongRate, target: ideal, dt: dt, targetRate: speedMps)
        alongMeters = stepped.0
        alongRate = stepped.1
    }

    private mutating func stepHeading(toward target: Double, dt: TimeInterval) {
        let wrapped = heading + Geo.shortestTurn(from: heading, to: target)
        let stepped = Self.damp(value: heading, rate: headingRate, target: wrapped, dt: dt)
        headingRate = stepped.1
        var next = stepped.0.truncatingRemainder(dividingBy: 360)
        if next < 0 { next += 360 }
        heading = next
    }

    private mutating func stepRaw(toward target: Coordinate, dt: TimeInterval) {
        guard var current = coordinate else { return }
        let lat = Self.damp(value: current.latitude, rate: rawRateLat, target: target.latitude, dt: dt)
        let lon = Self.damp(value: current.longitude, rate: rawRateLon, target: target.longitude, dt: dt)
        rawRateLat = lat.1
        rawRateLon = lon.1
        current.latitude = lat.0
        current.longitude = lon.0
        coordinate = current
    }

    private func idealAlong(now: Date, length: Double) -> Double {
        guard let anchorDate else { return anchorAlong }
        let elapsed = min(2, max(0, now.timeIntervalSince(anchorDate)))
        return min(length, max(0, anchorAlong + speedMps * elapsed))
    }

    private func predictedRaw(now: Date, fallback: Coordinate) -> Coordinate {
        guard let anchorDate, let course, speedMps > 0 else { return fallback }
        let elapsed = min(2, max(0, now.timeIntervalSince(anchorDate)))
        return Geo.offset(fallback, heading: course, meters: speedMps * elapsed)
    }

    private func snapshot() -> MotionSnapshot? {
        guard let coordinate else { return nil }
        return MotionSnapshot(coordinate: coordinate, heading: heading, alongMeters: alongMeters, snapped: snapped)
    }
}
