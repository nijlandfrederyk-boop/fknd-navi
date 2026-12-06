import Foundation

public enum TomTomProblem: Equatable, Sendable {
    case quotaExceeded
    case rejectedKey
    case noRoute
    case mapMatch
    case unavailable
    case other

    /// Dutch text for the driver. Never includes the request URL or the API key.
    public var dutchMessage: String {
        switch self {
        case .quotaExceeded:
            return "Het gratis limiet van je TomTom-sleutel is op. Nieuwe routes en zoekopdrachten doen het weer als het limiet opnieuw ingaat. Er wordt niets afgeschreven. De kaart, opgeslagen zoekresultaten en NDW-meldingen blijven beschikbaar."
        case .rejectedKey:
            return "TomTom weigert de sleutel. Controleer de sleutel in Instellingen. Er wordt niets in rekening gebracht."
        case .noRoute:
            return "Geen route gevonden voor deze vrachtwagen. Hoogte, gewicht of de ADR-code sluit deze wegen uit, of het punt ligt niet aan een weg."
        case .mapMatch:
            return "TomTom kan het vertrekpunt of de bestemming niet op een weg zetten. Kies een punt dichter bij een weg."
        case .unavailable:
            return "TomTom is tijdelijk niet bereikbaar. Probeer het zo opnieuw."
        case .other:
            return "De routeaanvraag is mislukt. Probeer het opnieuw."
        }
    }

    public static func classify(status: Int, body: Data) -> TomTomProblem? {
        if (200...299).contains(status) { return nil }
        let text = String(data: body, encoding: .utf8)?.lowercased() ?? ""
        if status == 429 { return .quotaExceeded }
        if status == 403 {
            if text.contains("quota") || text.contains("limit") || text.contains("too many") {
                return .quotaExceeded
            }
            return .rejectedKey
        }
        if status == 401 { return .rejectedKey }
        if text.contains("no_route_found") { return .noRoute }
        if text.contains("map_matching_failure") { return .mapMatch }
        if status >= 500 { return .unavailable }
        return .other
    }
}

public struct Place: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var subtitle: String
    public var coordinate: Coordinate

    public init(id: String, title: String, subtitle: String, coordinate: Coordinate) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.coordinate = coordinate
    }
}

public enum SearchResponse {
    public static func parse(_ data: Data) throws -> [Place] {
        let decoded: RawSearch
        do {
            decoded = try JSONDecoder().decode(RawSearch.self, from: data)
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
            return Place(id: id, title: title, subtitle: subtitle, coordinate: Coordinate(latitude: lat, longitude: lon))
        }
    }
}

private struct RawSearch: Decodable {
    var results: [RawSearchItem]?
}

private struct RawSearchItem: Decodable {
    var id: String?
    var poi: RawPOI?
    var address: RawAddress?
    var position: RawPosition?
}

private struct RawPOI: Decodable {
    var name: String?
}

private struct RawAddress: Decodable {
    var freeformAddress: String?
    var municipality: String?
}

private struct RawPosition: Decodable {
    var lat: Double
    var lon: Double
}
