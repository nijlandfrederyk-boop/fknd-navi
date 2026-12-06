import Foundation

public struct Coordinate: Hashable, Codable, Sendable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    /// `lat,lon` with a point as decimal separator, five places (~1 m).
    public var pathToken: String {
        let loc = Locale(identifier: "en_US_POSIX")
        let lat = String(format: "%.5f", locale: loc, latitude)
        let lon = String(format: "%.5f", locale: loc, longitude)
        return "\(lat),\(lon)"
    }
}

public enum Geo {
    public static func meters(_ a: Coordinate, _ b: Coordinate) -> Double {
        let lat = (a.latitude + b.latitude) * 0.5 * .pi / 180
        let dy = (a.latitude - b.latitude) * 111_132
        let dx = (a.longitude - b.longitude) * 111_320 * cos(lat)
        return (dx * dx + dy * dy).squareRoot()
    }

    /// Degrees clockwise from north.
    public static func bearing(_ from: Coordinate, _ to: Coordinate) -> Double {
        let lat1 = from.latitude * .pi / 180
        let lat2 = to.latitude * .pi / 180
        let dlon = (to.longitude - from.longitude) * .pi / 180
        let y = sin(dlon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dlon)
        let degrees = atan2(y, x) * 180 / .pi
        return (degrees + 360).truncatingRemainder(dividingBy: 360)
    }

    public static func angleDelta(_ a: Double, _ b: Double) -> Double {
        var delta = (a - b).truncatingRemainder(dividingBy: 360)
        if delta > 180 { delta -= 360 }
        if delta < -180 { delta += 360 }
        return abs(delta)
    }

    /// OSM `direction` is mapped both as the way the camera looks and as the
    /// direction of travel. Accept either, so a crossing road still drops out.
    public static func directionMatches(camera: Double?, travel: Double, tolerance: Double = 70) -> Bool {
        guard let camera else { return true }
        let direct = angleDelta(camera, travel)
        let opposite = angleDelta((camera + 180).truncatingRemainder(dividingBy: 360), travel)
        return min(direct, opposite) <= tolerance
    }

    public static func cumulative(_ points: [Coordinate]) -> [Double] {
        guard let first = points.first else { return [] }
        var totals = [0.0]
        var previous = first
        var sum = 0.0
        for point in points.dropFirst() {
            sum += meters(previous, point)
            totals.append(sum)
            previous = point
        }
        return totals
    }

    /// Distance from a point to the polyline, plus how far along the route the closest spot is.
    public static func project(_ point: Coordinate, onto points: [Coordinate], cumulative: [Double]) -> (distance: Double, along: Double, index: Int) {
        guard points.count >= 2, cumulative.count == points.count else {
            if let only = points.first {
                return (meters(point, only), 0, 0)
            }
            return (Double.greatestFiniteMagnitude, 0, 0)
        }
        var bestDistance = Double.greatestFiniteMagnitude
        var bestAlong = 0.0
        var bestIndex = 0
        for index in 0..<(points.count - 1) {
            let hit = project(point, segmentStart: points[index], segmentEnd: points[index + 1])
            if hit.distance < bestDistance {
                bestDistance = hit.distance
                bestAlong = cumulative[index] + hit.along
                bestIndex = index
            }
        }
        return (bestDistance, bestAlong, bestIndex)
    }

    /// `along` is meters from the segment start, clamped to the segment.
    static func project(_ point: Coordinate, segmentStart a: Coordinate, segmentEnd b: Coordinate) -> (distance: Double, along: Double) {
        let lat = (a.latitude + b.latitude) * 0.5 * .pi / 180
        let mLat = 111_132.0
        let mLon = 111_320.0 * cos(lat)
        let ax = 0.0
        let ay = 0.0
        let bx = (b.longitude - a.longitude) * mLon
        let by = (b.latitude - a.latitude) * mLat
        let px = (point.longitude - a.longitude) * mLon
        let py = (point.latitude - a.latitude) * mLat
        let lengthSquared = bx * bx + by * by
        let t: Double
        if lengthSquared < 1 {
            t = 0
        } else {
            t = min(1, max(0, (px * bx + py * by) / lengthSquared))
        }
        let dx = px - t * bx
        let dy = py - t * by
        let segmentLength = lengthSquared.squareRoot()
        return ((dx * dx + dy * dy).squareRoot(), t * segmentLength)
    }

    public static func metersToPolyline(_ point: Coordinate, _ line: [Coordinate]) -> Double {
        let cumulative = cumulative(line)
        return project(point, onto: line, cumulative: cumulative).distance
    }

    /// Shortest signed turn from `from` to `to`, in degrees, in -180...180.
    public static func shortestTurn(from: Double, to: Double) -> Double {
        var delta = (to - from).truncatingRemainder(dividingBy: 360)
        if delta > 180 { delta -= 360 }
        if delta <= -180 { delta += 360 }
        return delta
    }

    public static func lerpAngle(from: Double, to: Double, fraction: Double) -> Double {
        let turned = from + shortestTurn(from: from, to: to) * fraction
        let wrapped = turned.truncatingRemainder(dividingBy: 360)
        return wrapped < 0 ? wrapped + 360 : wrapped
    }

    /// Point and forward bearing at a distance along the polyline.
    /// `hint` is the last segment index, so a frame does not rescan the whole route.
    public static func point(along meters: Double, points: [Coordinate], cumulative: [Double], hint: Int = 0) -> (coordinate: Coordinate, bearing: Double, index: Int)? {
        guard let first = points.first, points.count >= 2, cumulative.count == points.count else {
            return points.first.map { ($0, 0, 0) }
        }
        if meters <= 0 {
            return (first, bearing(first, points[1]), 0)
        }
        let length = cumulative[cumulative.count - 1]
        if meters >= length {
            let index = points.count - 2
            return (points[points.count - 1], bearing(points[index], points[index + 1]), index)
        }
        var index = min(max(0, hint), cumulative.count - 2)
        if cumulative[index + 1] < meters {
            while index < cumulative.count - 2, cumulative[index + 1] < meters {
                index += 1
            }
        } else {
            while index > 0, cumulative[index] > meters {
                index -= 1
            }
        }
        let span = cumulative[index + 1] - cumulative[index]
        let fraction = span < 0.01 ? 0 : (meters - cumulative[index]) / span
        let start = points[index]
        let end = points[index + 1]
        let coordinate = Coordinate(
            latitude: start.latitude + (end.latitude - start.latitude) * fraction,
            longitude: start.longitude + (end.longitude - start.longitude) * fraction
        )
        return (coordinate, bearing(start, end), index)
    }

    public static func offset(_ coordinate: Coordinate, heading: Double, meters: Double) -> Coordinate {
        let radians = heading * .pi / 180
        let latitude = coordinate.latitude + (meters * cos(radians)) / 111_132
        let longitude = coordinate.longitude + (meters * sin(radians)) / (111_320 * max(0.2, cos(coordinate.latitude * .pi / 180)))
        return Coordinate(latitude: latitude, longitude: longitude)
    }
}
