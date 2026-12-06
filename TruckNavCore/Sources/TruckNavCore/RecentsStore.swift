import Foundation

public enum RecentHit: Equatable, Sendable {
    case row
    case star
}

public enum RecentTap: Equatable, Sendable {
    case route(id: String)
    case favorite(id: String)

    /// A row tap always routes. Only the star changes a favorite.
    public static func resolve(hit: RecentHit, placeID: String) -> RecentTap {
        switch hit {
        case .row: return .route(id: placeID)
        case .star: return .favorite(id: placeID)
        }
    }
}

public enum AfterRoutes: Equatable, Sendable {
    case choice
    case startFastest

    public static func decide(directStart: Bool) -> AfterRoutes {
        directStart ? .startFastest : .choice
    }
}

public enum RecentsStore {
    public static let limit = 10

    public static func add(_ place: Place, to recents: [Place]) -> [Place] {
        var next = recents.filter { !same($0, place) }
        next.insert(place, at: 0)
        return Array(next.prefix(limit))
    }

    public static func removing(at offsets: IndexSet, from recents: [Place]) -> [Place] {
        var next = recents
        for index in offsets.sorted(by: >) where next.indices.contains(index) {
            next.remove(at: index)
        }
        return next
    }

    public static func same(_ lhs: Place, _ rhs: Place) -> Bool {
        if lhs.id == rhs.id { return true }
        let left = lhs.title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "nl_NL"))
        let right = rhs.title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "nl_NL"))
        return left == right && Geo.meters(lhs.coordinate, rhs.coordinate) < 40
    }
}
