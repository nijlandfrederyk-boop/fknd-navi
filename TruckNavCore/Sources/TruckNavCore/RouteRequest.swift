import Foundation

public struct RouteRequest: Equatable, Sendable {
    public var origin: Coordinate
    public var destination: Coordinate
    public var vehicle: VehicleProfile
    public var apiKey: String
    public var headingDegrees: Int?

    public init(
        origin: Coordinate,
        destination: Coordinate,
        vehicle: VehicleProfile,
        apiKey: String,
        headingDegrees: Int? = nil
    ) {
        self.origin = origin
        self.destination = destination
        self.vehicle = vehicle
        self.apiKey = apiKey
        self.headingDegrees = headingDegrees
    }

    /// Query items without a fixed order dependency for tests. The key is included.
    /// A value of zero is omitted: TomTom treats 0 as "do not apply this restriction".
    public var queryItems: [URLQueryItem] {
        var items: [URLQueryItem] = [
            URLQueryItem(name: "travelMode", value: "truck"),
            URLQueryItem(name: "traffic", value: "true"),
            URLQueryItem(name: "routeType", value: "fastest"),
            URLQueryItem(name: "language", value: "nl-NL"),
            URLQueryItem(name: "instructionsType", value: "text"),
            URLQueryItem(name: "computeTravelTimeFor", value: "all"),
            URLQueryItem(name: "vehicleCommercial", value: "true")
        ]
        if vehicle.heightMeters > 0 {
            items.append(URLQueryItem(name: "vehicleHeight", value: Self.meters(vehicle.heightMeters)))
        }
        if vehicle.widthMeters > 0 {
            items.append(URLQueryItem(name: "vehicleWidth", value: Self.meters(vehicle.widthMeters)))
        }
        if vehicle.lengthMeters > 0 {
            items.append(URLQueryItem(name: "vehicleLength", value: Self.meters(vehicle.lengthMeters)))
        }
        if vehicle.totalWeightKg > 0 {
            items.append(URLQueryItem(name: "vehicleWeight", value: String(vehicle.totalWeightKg)))
        }
        if vehicle.axleWeightKg > 0 {
            items.append(URLQueryItem(name: "vehicleAxleWeight", value: String(vehicle.axleWeightKg)))
        }
        if vehicle.axleCount > 0 {
            items.append(URLQueryItem(name: "vehicleNumberOfAxles", value: String(vehicle.axleCount)))
        }
        if (1...250).contains(vehicle.maxSpeedKmh) {
            items.append(URLQueryItem(name: "vehicleMaxSpeed", value: String(vehicle.maxSpeedKmh)))
        }
        if vehicle.adrEnabled, let code = vehicle.adr.tomtomParameter {
            items.append(URLQueryItem(name: "vehicleAdrTunnelRestrictionCode", value: code))
        }
        items.append(URLQueryItem(name: "vehicleEngineType", value: vehicle.engine.tomtomParameter))
        let loads = vehicle.hazmat.map(\.rawValue).sorted()
        for load in loads {
            items.append(URLQueryItem(name: "vehicleLoadType", value: load))
        }
        items.append(URLQueryItem(name: "maxAlternatives", value: "2"))
        items.append(URLQueryItem(name: "alternativeType", value: "anyRoute"))
        items.append(URLQueryItem(name: "sectionType", value: "speedLimit"))
        items.append(URLQueryItem(name: "sectionType", value: "traffic"))
        items.append(URLQueryItem(name: "sectionType", value: "lanes"))
        if let headingDegrees, (0...359).contains(headingDegrees) {
            items.append(URLQueryItem(name: "vehicleHeading", value: String(headingDegrees)))
        }
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty {
            items.append(URLQueryItem(name: "key", value: key))
        }
        return items
    }

    public func url() -> URL? {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        let locations = "\(origin.pathToken):\(destination.pathToken)"
        guard var components = URLComponents(string: "https://api.tomtom.com/routing/1/calculateRoute/\(locations)/json") else {
            return nil
        }
        components.queryItems = queryItems
        return components.url
    }

    static func meters(_ value: Double) -> String {
        String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value)
    }
}

public struct SearchRequest: Equatable, Sendable {
    public var query: String
    public var bias: Coordinate?
    public var apiKey: String
    public var typeahead: Bool

    public init(query: String, bias: Coordinate?, apiKey: String, typeahead: Bool = false) {
        self.query = query
        self.bias = bias
        self.apiKey = apiKey
        self.typeahead = typeahead
    }

    public func url() -> URL? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !key.isEmpty else { return nil }
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/")
        guard let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        guard var components = URLComponents(string: "https://api.tomtom.com/search/2/search/\(encoded).json") else {
            return nil
        }
        var items = [
            URLQueryItem(name: "key", value: key),
            URLQueryItem(name: "language", value: "nl-NL"),
            URLQueryItem(name: "limit", value: typeahead ? "5" : "8"),
            URLQueryItem(name: "countrySet", value: "NL,BE,DE")
        ]
        if typeahead {
            items.append(URLQueryItem(name: "typeahead", value: "true"))
        }
        if let bias {
            let loc = Locale(identifier: "en_US_POSIX")
            let lat = String(format: "%.4f", locale: loc, bias.latitude)
            let lon = String(format: "%.4f", locale: loc, bias.longitude)
            items.append(URLQueryItem(name: "geobias", value: "point:\(lat),\(lon)"))
        }
        components.queryItems = items
        return components.url
    }
}
