import Foundation

public enum SuggestionSource: String, Codable, Equatable, Sendable {
    case apple
    case tomtom
}

public struct PlaceSuggestion: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var address: String
    public var distanceMeters: Double?
    public var coordinate: Coordinate?
    public var source: SuggestionSource

    public init(
        id: String,
        title: String,
        address: String,
        distanceMeters: Double?,
        coordinate: Coordinate?,
        source: SuggestionSource
    ) {
        self.id = id
        self.title = title
        self.address = address
        self.distanceMeters = distanceMeters
        self.coordinate = coordinate
        self.source = source
    }

    public var place: Place? {
        guard let coordinate else { return nil }
        return Place(id: id, title: title, subtitle: address, coordinate: coordinate)
    }
}

public enum SuggestionList {
    /// Apple results stay first. A TomTom hit that is the same place fills in a missing coordinate instead of appearing twice.
    public static func merge(apple: [PlaceSuggestion], tomtom: [PlaceSuggestion], limit: Int = 8) -> [PlaceSuggestion] {
        var merged: [PlaceSuggestion] = []
        for item in apple + tomtom {
            if let index = merged.firstIndex(where: { same($0, item) }) {
                merged[index] = prefer(merged[index], item)
            } else {
                merged.append(item)
            }
        }
        let ranked = merged.sorted { lhs, rhs in
            switch (lhs.distanceMeters, rhs.distanceMeters) {
            case let (left?, right?): return left < right
            case (nil, _?): return false
            case (_?, nil): return true
            default: return false
            }
        }
        return Array(ranked.prefix(max(0, limit)))
    }

    static func same(_ lhs: PlaceSuggestion, _ rhs: PlaceSuggestion) -> Bool {
        if let a = lhs.coordinate, let b = rhs.coordinate, Geo.meters(a, b) < 120 {
            return true
        }
        let leftTitle = tokens(lhs.title)
        let rightTitle = tokens(rhs.title)
        guard !leftTitle.isEmpty, !rightTitle.isEmpty else { return false }
        let titlesMatch = leftTitle == rightTitle
            || (min(leftTitle.count, rightTitle.count) >= 2 && (leftTitle.isSubset(of: rightTitle) || rightTitle.isSubset(of: leftTitle)))
        guard titlesMatch else { return false }
        let leftTokens = tokens(lhs.address)
        let rightTokens = tokens(rhs.address)
        if leftTokens.isEmpty || rightTokens.isEmpty { return true }
        return !leftTokens.isDisjoint(with: rightTokens)
    }

    static func prefer(_ current: PlaceSuggestion, _ incoming: PlaceSuggestion) -> PlaceSuggestion {
        var kept = current.source == .apple || incoming.source != .apple ? current : incoming
        let other = kept.id == current.id && kept.source == current.source ? incoming : current
        if kept.coordinate == nil { kept.coordinate = other.coordinate }
        if kept.distanceMeters == nil { kept.distanceMeters = other.distanceMeters }
        if kept.address.isEmpty { kept.address = other.address }
        return kept
    }

    static func tokens(_ text: String) -> Set<String> {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "nl_NL"))
            .replacingOccurrences(of: "+", with: " ")
            .lowercased()
        let parts = folded.split { !$0.isLetter && !$0.isNumber }
        return Set(parts.map(String.init).filter { $0.count >= 2 })
    }
}

public enum TomTomSuggestions {
    public static func parse(_ data: Data) throws -> [PlaceSuggestion] {
        let decoded: Raw
        do {
            decoded = try JSONDecoder().decode(Raw.self, from: data)
        } catch {
            throw RouteParseError.malformed
        }
        return (decoded.results ?? []).compactMap { item in
            guard let lat = item.position?.lat, let lon = item.position?.lon else { return nil }
            let address = item.address?.freeformAddress?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let name = item.poi?.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let title = name.isEmpty ? (address.isEmpty ? "Plaats" : address) : name
            let subtitle = name.isEmpty ? (item.address?.municipality ?? "") : address
            let id = item.id ?? "\(lat),\(lon)"
            return PlaceSuggestion(
                id: id,
                title: title,
                address: subtitle,
                distanceMeters: item.dist,
                coordinate: Coordinate(latitude: lat, longitude: lon),
                source: .tomtom
            )
        }
    }

    private struct Raw: Decodable {
        var results: [Item]?
    }

    private struct Item: Decodable {
        var id: String?
        var dist: Double?
        var poi: POI?
        var address: Address?
        var position: Position?
    }

    private struct POI: Decodable { var name: String? }
    private struct Address: Decodable {
        var freeformAddress: String?
        var municipality: String?
    }
    private struct Position: Decodable {
        var lat: Double
        var lon: Double
    }
}
