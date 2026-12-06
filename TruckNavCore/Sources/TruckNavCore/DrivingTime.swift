import Foundation

/// A practical reading of EU 561/2006 for one driver: 4,5 hours of driving, then a 45 minute break.
/// Daily driving shown here is the time accumulated since local midnight. It is a reminder, not a tachograph.
public struct DrivingClock: Codable, Equatable, Sendable {
    public static let moveKmh = 10.0
    public static let continuousLimit = 4.5 * 3600
    public static let requiredBreak = 45 * 60
    public static let thirtySeconds = 30 * 60
    public static let tenSeconds = 10 * 60

    public var dayKey: String
    public var drivingTodaySeconds: Int
    public var continuousSeconds: Int
    public var breakSeconds: Int

    public init(
        dayKey: String = "",
        drivingTodaySeconds: Int = 0,
        continuousSeconds: Int = 0,
        breakSeconds: Int = 0
    ) {
        self.dayKey = dayKey
        self.drivingTodaySeconds = drivingTodaySeconds
        self.continuousSeconds = continuousSeconds
        self.breakSeconds = breakSeconds
    }

    public static func dayKey(for date: Date, timeZone: TimeZone = TimeZone(identifier: "Europe/Amsterdam") ?? .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    public var secondsUntilMandatoryBreak: Int {
        max(0, Int(Self.continuousLimit) - continuousSeconds)
    }

    /// Seconds of the 45 minute break still to take. Zero once the continuous clock has been reset.
    public var breakRemaining: Int {
        guard continuousSeconds > 0 else { return 0 }
        return max(0, Int(Self.requiredBreak) - breakSeconds)
    }

    public mutating func tick(speedKmh: Double?, elapsed: TimeInterval, now: Date) {
        let key = Self.dayKey(for: now)
        if dayKey != key {
            dayKey = key
            drivingTodaySeconds = 0
        }
        let dt = Int(elapsed.rounded())
        guard dt > 0, dt <= 60 else { return }
        if (speedKmh ?? 0) > Self.moveKmh {
            drivingTodaySeconds += dt
            continuousSeconds += dt
        } else if continuousSeconds > 0 {
            breakSeconds += dt
            if breakSeconds >= Int(Self.requiredBreak) {
                continuousSeconds = 0
                breakSeconds = 0
            }
        }
    }

    /// Fires once when the continuous clock crosses 30 minutes before the limit, then 10 minutes before.
    public static func crossedWarning(before: Int, after: Int) -> DrivingWarning? {
        let thirty = Int(continuousLimit) - thirtySeconds
        let ten = Int(continuousLimit) - tenSeconds
        if before < thirty && after >= thirty { return .thirty }
        if before < ten && after >= ten { return .ten }
        return nil
    }

    /// Extra seconds to add to the ETA when the remaining drive does not fit before the 4,5 hour break.
    public static func extraBreakSeconds(continuous: Int, breakTaken: Int, remainingTravel: Int) -> Int {
        guard continuous + remainingTravel > Int(continuousLimit) else { return 0 }
        let taken = min(Int(requiredBreak), max(0, breakTaken))
        return Int(requiredBreak) - taken
    }
}

public enum DrivingWarning: String, Codable, Equatable, Sendable {
    case thirty
    case ten

    public var minutes: Int { self == .thirty ? 30 : 10 }

    public func dutch(showerParkings: Int) -> String {
        if showerParkings > 0 {
            let noun = showerParkings == 1 ? "parking met douche" : "parkings met douche"
            return "Pauze over \(minutes) min: \(showerParkings) \(noun) binnen bereik"
        }
        return "Pauze over \(minutes) minuten."
    }
}

public struct TripEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var date: Date
    public var from: String
    public var to: String
    public var kilometers: Double
    public var drivingSeconds: Int

    public init(id: String, date: Date, from: String, to: String, kilometers: Double, drivingSeconds: Int) {
        self.id = id
        self.date = date
        self.from = from
        self.to = to
        self.kilometers = kilometers
        self.drivingSeconds = drivingSeconds
    }
}

public enum TripLog {
    public static func csv(_ trips: [TripEntry]) -> String {
        var lines = ["datum,van,naar,km,rijtijd_min"]
        let formatter = ISO8601DateFormatter()
        for trip in trips {
            let km = String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), trip.kilometers)
            let minutes = Int((Double(trip.drivingSeconds) / 60).rounded())
            lines.append([
                formatter.string(from: trip.date),
                escape(trip.from),
                escape(trip.to),
                km,
                String(minutes)
            ].joined(separator: ","))
        }
        return lines.joined(separator: "\n")
    }

    static func escape(_ text: String) -> String {
        let cleaned = text.replacingOccurrences(of: "\"", with: "\"\"")
        if cleaned.contains(",") || cleaned.contains("\n") || cleaned.contains("\"") {
            return "\"\(cleaned)\""
        }
        return cleaned
    }
}
