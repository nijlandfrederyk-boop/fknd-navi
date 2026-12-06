import Foundation

public enum TrafficKind: String, Codable, Sendable {
    case accident
    case obstruction
    case closure
    case roadworks
    case speed
    case diversion
    case bridge
    case congestion
    case other
}

public struct TrafficEvent: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var kind: TrafficKind
    public var title: String
    public var detail: String?
    public var pin: Coordinate
    public var line: [Coordinate]
    public var starts: Date?
    public var ends: Date?
    public var feed: String
    public var severity: String?

    public init(
        id: String,
        kind: TrafficKind,
        title: String,
        detail: String? = nil,
        pin: Coordinate,
        line: [Coordinate] = [],
        starts: Date? = nil,
        ends: Date? = nil,
        feed: String,
        severity: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.detail = detail
        self.pin = pin
        self.line = line
        self.starts = starts
        self.ends = ends
        self.feed = feed
        self.severity = severity
    }
}

public enum NDWDate {
    public static func parse(_ raw: String) -> Date? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let dot = text.firstIndex(of: ".") {
            let rest = text[text.index(after: dot)...]
            if let zone = rest.firstIndex(where: { $0 == "Z" || $0 == "+" || $0 == "-" }) {
                text = String(text[..<dot]) + String(rest[zone...])
            }
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }
}

public enum NDWParser {
    public static func parse(xml: String, feed: String) -> [TrafficEvent] {
        var events: [TrafficEvent] = []
        var stack: [String] = []
        var builder: SituationBuilder?
        var index = xml.startIndex

        func finishText(_ text: String) {
            guard var current = builder, let name = stack.last else { return }
            let trimmed = decode(text).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            switch name {
            case "posList":
                current.posLists.append(trimmed)
            case "latitude":
                current.latitudes.append(trimmed)
            case "longitude":
                current.longitudes.append(trimmed)
            case "overallStartTime":
                if current.start == nil { current.start = trimmed }
            case "overallEndTime":
                current.end = trimmed
            case "overallSeverity":
                if current.severity == nil { current.severity = trimmed }
            case "value":
                if stack.contains("comment") || stack.contains("causeDescription") {
                    current.comments.append(trimmed)
                }
            default:
                if name.hasSuffix("Type"), name != "sourceType" {
                    current.subtypes.append(trimmed)
                }
            }
            builder = current
        }

        while index < xml.endIndex {
            guard let lt = xml[index...].firstIndex(of: "<") else {
                finishText(String(xml[index...]))
                break
            }
            if lt > index {
                finishText(String(xml[index..<lt]))
            }
            guard let gt = xml[lt...].firstIndex(of: ">") else { break }
            let inner = xml[xml.index(after: lt)..<gt]
            index = xml.index(after: gt)
            if inner.hasPrefix("!") || inner.hasPrefix("?") { continue }
            let closing = inner.hasPrefix("/")
            let selfClosing = inner.hasSuffix("/")
            let body = closing ? inner.dropFirst() : (selfClosing ? inner.dropLast() : inner)
            let name = localName(String(body))
            if closing {
                if stack.last == name { stack.removeLast() }
                if name == "situation", let built = builder?.event(feed: feed) {
                    events.append(built)
                    builder = nil
                } else if name == "situation" {
                    builder = nil
                }
                continue
            }
            let attrs = attributes(String(body))
            if name == "situation" {
                builder = SituationBuilder(id: attrs["id"] ?? "ndw-\(events.count)")
            } else if name == "situationRecord", var current = builder, let type = attrs["type"] {
                current.recordTypes.append(localName(type))
                builder = current
            }
            stack.append(name)
            if selfClosing {
                if stack.last == name { stack.removeLast() }
            }
        }
        return events
    }

    static func localName(_ raw: String) -> String {
        let token = raw.split(whereSeparator: { $0.isWhitespace || $0 == "/" }).first.map(String.init) ?? raw
        guard let colon = token.lastIndex(of: ":") else { return token }
        return String(token[token.index(after: colon)...])
    }

    static func attributes(_ body: String) -> [String: String] {
        var result: [String: String] = [:]
        var index = body.startIndex
        while index < body.endIndex {
            while index < body.endIndex, body[index].isWhitespace { index = body.index(after: index) }
            let nameStart = index
            while index < body.endIndex, body[index] != "=", !body[index].isWhitespace, body[index] != "/" {
                index = body.index(after: index)
            }
            let name = String(body[nameStart..<index])
            if name.isEmpty {
                if index < body.endIndex { index = body.index(after: index) }
                continue
            }
            while index < body.endIndex, body[index].isWhitespace { index = body.index(after: index) }
            guard index < body.endIndex, body[index] == "=" else { continue }
            index = body.index(after: index)
            while index < body.endIndex, body[index].isWhitespace { index = body.index(after: index) }
            guard index < body.endIndex else { break }
            let quote = body[index]
            guard quote == "\"" || quote == "'" else { continue }
            index = body.index(after: index)
            let valueStart = index
            while index < body.endIndex, body[index] != quote { index = body.index(after: index) }
            result[localName(name)] = String(body[valueStart..<index])
            if index < body.endIndex { index = body.index(after: index) }
        }
        return result
    }

    static func decode(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
    }
}

private struct SituationBuilder {
    var id: String
    var recordTypes: [String] = []
    var subtypes: [String] = []
    var comments: [String] = []
    var posLists: [String] = []
    var latitudes: [String] = []
    var longitudes: [String] = []
    var start: String?
    var end: String?
    var severity: String?

    func event(feed: String) -> TrafficEvent? {
        let line = bestLine()
        let points = pairedPoints()
        let geometry = line.isEmpty ? points : line
        guard !geometry.isEmpty else { return nil }
        let label = Self.label(recordType: recordTypes.first ?? "", subtypes: subtypes)
        let uniqueComments = comments.reduce(into: [String]()) { list, item in
            if !list.contains(item) { list.append(item) }
        }
        let detail = uniqueComments.first { $0.caseInsensitiveCompare(label.title) != .orderedSame }
        return TrafficEvent(
            id: id,
            kind: label.kind,
            title: label.title,
            detail: detail,
            pin: geometry[geometry.count / 2],
            line: Self.simplify(geometry, max: 24),
            starts: start.flatMap(NDWDate.parse),
            ends: end.flatMap(NDWDate.parse),
            feed: feed,
            severity: severity
        )
    }

    func bestLine() -> [Coordinate] {
        let parsed = posLists.map(Self.coordinates(fromPosList:)).max { $0.count < $1.count } ?? []
        return parsed
    }

    func pairedPoints() -> [Coordinate] {
        let count = min(latitudes.count, longitudes.count)
        var points: [Coordinate] = []
        for index in 0..<count {
            guard let lat = Double(latitudes[index]), let lon = Double(longitudes[index]) else { continue }
            points.append(Coordinate(latitude: lat, longitude: lon))
        }
        return points
    }

    static func coordinates(fromPosList text: String) -> [Coordinate] {
        let numbers = text.split(whereSeparator: { $0.isWhitespace }).compactMap { Double($0) }
        guard numbers.count >= 2 else { return [] }
        var points: [Coordinate] = []
        var index = 0
        while index + 1 < numbers.count {
            points.append(Coordinate(latitude: numbers[index], longitude: numbers[index + 1]))
            index += 2
        }
        return points
    }

    static func simplify(_ points: [Coordinate], max: Int) -> [Coordinate] {
        guard points.count > max, max >= 2 else { return points }
        var result: [Coordinate] = []
        let step = Double(points.count - 1) / Double(max - 1)
        for index in 0..<max {
            let position = min(points.count - 1, Int((Double(index) * step).rounded()))
            result.append(points[position])
        }
        return result
    }

    static func label(recordType: String, subtypes: [String]) -> (kind: TrafficKind, title: String) {
        let set = Set(subtypes)
        if set.contains("bridgeSwingInOperation") || recordType == "bridge" {
            return (.bridge, "Brugopening")
        }
        if recordType == "Accident" || set.contains("accident") {
            return (.accident, "Ongeval")
        }
        if set.contains("brokenDownVehicle") { return (.obstruction, "Pechvoertuig") }
        if set.contains("objectOnTheRoad") { return (.obstruction, "Obstakel op de weg") }
        if recordType == "VehicleObstruction" { return (.obstruction, "Voertuig op de rijbaan") }
        if recordType == "GeneralObstruction" { return (.obstruction, "Obstakel") }
        if set.contains("stationaryTraffic") { return (.congestion, "Stilstaand verkeer") }
        if set.contains("slowTraffic") { return (.congestion, "Langzaam verkeer") }
        if recordType == "AbnormalTraffic" { return (.congestion, "Verstoring") }
        if set.contains("roadClosed") || set.contains("carriagewayClosures") { return (.closure, "Afsluiting") }
        if set.contains("laneClosures") { return (.closure, "Rijstrook dicht") }
        if set.contains("followDiversionSigns") { return (.diversion, "Omleiding") }
        if set.contains("speedRestrictionInOperation") { return (.speed, "Snelheidsbeperking") }
        if set.contains("lanesDeviated") { return (.roadworks, "Rijstroken verlegd") }
        if set.contains("narrowLanes") { return (.roadworks, "Versmalde rijstroken") }
        if set.contains("hardShoulderRunningInOperation") { return (.other, "Spitsstrook open") }
        if set.contains("roadworks") || set.contains("roadMaintenance") || set.contains("constructionWork")
            || recordType == "MaintenanceWorks" || recordType == "ConstructionWorks" {
            return (.roadworks, "Wegwerkzaamheden")
        }
        if set.contains("publicEvent") { return (.other, "Evenement") }
        if recordType == "RoadOrCarriagewayOrLaneManagement" { return (.roadworks, "Verkeersmaatregel") }
        return (.other, "Melding")
    }
}

public enum TrafficFilter {
    public static let noordHolland = (minLat: 52.15, maxLat: 53.20, minLon: 4.30, maxLon: 5.30)
    public static let bridgeWindow: TimeInterval = 8 * 3600
    public static let nearRouteMeters = 8_000.0
    public static let nearUserMeters = 50_000.0

    public static func relevant(
        _ events: [TrafficEvent],
        user: Coordinate?,
        route: [Coordinate]?,
        now: Date
    ) -> [TrafficEvent] {
        let routeLine = (route?.count ?? 0) >= 2 ? route! : nil
        let kept = events.filter { event in
            if let ends = event.ends, ends < now { return false }
            if event.kind == .bridge {
                guard let starts = event.starts else { return false }
                if starts > now.addingTimeInterval(bridgeWindow) { return false }
                if let ends = event.ends, ends < now { return false }
            }
            if let routeLine {
                return Geo.metersToPolyline(event.pin, routeLine) <= nearRouteMeters
                    || (user.map { Geo.meters(event.pin, $0) <= nearUserMeters } ?? false)
            }
            if let user {
                return Geo.meters(event.pin, user) <= nearUserMeters
            }
            return event.pin.latitude >= noordHolland.minLat
                && event.pin.latitude <= noordHolland.maxLat
                && event.pin.longitude >= noordHolland.minLon
                && event.pin.longitude <= noordHolland.maxLon
        }
        return kept.sorted { lhs, rhs in
            guard let user else { return lhs.title < rhs.title }
            return Geo.meters(lhs.pin, user) < Geo.meters(rhs.pin, user)
        }
    }
}
