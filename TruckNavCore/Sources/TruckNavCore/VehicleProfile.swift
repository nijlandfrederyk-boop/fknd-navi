import Foundation

/// ADR tunnel code. `geen` omits the TomTom parameter, so no tunnel restriction is applied.
/// B avoids B–E, C avoids C–E, D avoids D–E, E avoids E. Independent of the hazmat load types.
public enum ADRTunnelCode: String, Codable, CaseIterable, Sendable {
    case geen
    case B
    case C
    case D
    case E

    public var tomtomParameter: String? {
        self == .geen ? nil : rawValue
    }

    public var dutchTitle: String {
        switch self {
        case .geen: return "Geen"
        case .B: return "B"
        case .C: return "C"
        case .D: return "D"
        case .E: return "E"
        }
    }

    public var dutchDetail: String {
        switch self {
        case .geen: return "Geen ADR-tunnelbeperking"
        case .B: return "Niet door tunnels B, C, D en E"
        case .C: return "Niet door tunnels C, D en E"
        case .D: return "Niet door tunnels D en E"
        case .E: return "Niet door tunnels E"
        }
    }
}

/// Generic hazmat classes for countries outside the US, which is what TomTom expects in the Netherlands.
public enum HazmatLoad: String, Codable, CaseIterable, Sendable {
    case explosive = "otherHazmatExplosive"
    case general = "otherHazmatGeneral"
    case harmfulToWater = "otherHazmatHarmfulToWater"

    public var dutchTitle: String {
        switch self {
        case .explosive: return "Explosieven"
        case .general: return "Overige gevaarlijke stoffen"
        case .harmfulToWater: return "Schadelijk voor water"
        }
    }
}

public enum EngineKind: String, Codable, CaseIterable, Sendable {
    case combustion
    case electric

    /// TomTom `vehicleEngineType`.
    public var tomtomParameter: String { rawValue }

    public var dutchTitle: String {
        switch self {
        case .combustion: return "Verbranding"
        case .electric: return "Elektrisch"
        }
    }
}

public enum EmissionClass: String, Codable, CaseIterable, Sendable {
    case euro3
    case euro4
    case euro5
    case euro6
    case electric

    public var dutchTitle: String {
        switch self {
        case .euro3: return "Euro 3"
        case .euro4: return "Euro 4"
        case .euro5: return "Euro 5"
        case .euro6: return "Euro 6"
        case .electric: return "Elektrisch"
        }
    }

    /// Older classes are the ones a Dutch milieuzone often restricts. Euro 6 and electric are not flagged.
    public var mayBeRestricted: Bool {
        switch self {
        case .euro3, .euro4, .euro5: return true
        case .euro6, .electric: return false
        }
    }
}

public struct VehicleProfile: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var heightMeters: Double
    public var widthMeters: Double
    public var lengthMeters: Double
    public var totalWeightKg: Int
    public var axleWeightKg: Int
    public var axleCount: Int
    public var maxSpeedKmh: Int
    public var adr: ADRTunnelCode
    public var adrEnabled: Bool
    public var hazmat: [HazmatLoad]
    public var hasTrailer: Bool
    public var engine: EngineKind
    public var emission: EmissionClass

    public init(
        heightMeters: Double,
        widthMeters: Double,
        lengthMeters: Double,
        totalWeightKg: Int,
        axleWeightKg: Int,
        axleCount: Int,
        maxSpeedKmh: Int,
        adr: ADRTunnelCode,
        hazmat: [HazmatLoad],
        id: String = "trekker",
        name: String = "Trekker + oplegger",
        adrEnabled: Bool = true,
        hasTrailer: Bool = true,
        engine: EngineKind = .combustion,
        emission: EmissionClass = .euro6
    ) {
        self.id = id
        self.name = name
        self.heightMeters = heightMeters
        self.widthMeters = widthMeters
        self.lengthMeters = lengthMeters
        self.totalWeightKg = totalWeightKg
        self.axleWeightKg = axleWeightKg
        self.axleCount = axleCount
        self.maxSpeedKmh = maxSpeedKmh
        self.adr = adr
        self.adrEnabled = adrEnabled
        self.hazmat = hazmat
        self.hasTrailer = hasTrailer
        self.engine = engine
        self.emission = emission
    }

    /// A typical Dutch tractor with trailer. Motorways are 80 km/h for trucks over 3,5 t.
    public static let standard = VehicleProfile(
        heightMeters: 4.0,
        widthMeters: 2.55,
        lengthMeters: 16.5,
        totalWeightKg: 40_000,
        axleWeightKg: 11_500,
        axleCount: 5,
        maxSpeedKmh: 80,
        adr: .geen,
        hazmat: [],
        id: "trekker",
        name: "Trekker + oplegger",
        hasTrailer: true
    )

    public static let bakwagen = VehicleProfile(
        heightMeters: 3.80,
        widthMeters: 2.55,
        lengthMeters: 10.0,
        totalWeightKg: 18_000,
        axleWeightKg: 8_000,
        axleCount: 2,
        maxSpeedKmh: 80,
        adr: .geen,
        hazmat: [],
        id: "bakwagen",
        name: "Bakwagen",
        hasTrailer: false
    )

    public static let solo = VehicleProfile(
        heightMeters: 4.0,
        widthMeters: 2.50,
        lengthMeters: 6.5,
        totalWeightKg: 7_500,
        axleWeightKg: 6_500,
        axleCount: 2,
        maxSpeedKmh: 80,
        adr: .geen,
        hazmat: [],
        id: "solo",
        name: "Solo trekker",
        hasTrailer: false
    )

    public static let presets: [VehicleProfile] = [.standard, .bakwagen, .solo]

    public func validationMessage() -> String? {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Geef het voertuig een naam." }
        if !(1.5...5.0).contains(heightMeters) { return "Hoogte moet tussen 1,50 en 5,00 m liggen." }
        if !(1.5...3.5).contains(widthMeters) { return "Breedte moet tussen 1,50 en 3,50 m liggen." }
        if !(3...25).contains(lengthMeters) { return "Lengte moet tussen 3 en 25 m liggen." }
        if !(3_500...60_000).contains(totalWeightKg) { return "Gewicht moet tussen 3.500 en 60.000 kg liggen." }
        if !(1_000...20_000).contains(axleWeightKg) { return "Asdruk moet tussen 1.000 en 20.000 kg liggen." }
        if !(2...10).contains(axleCount) { return "Aantal assen moet tussen 2 en 10 liggen." }
        if !(30...120).contains(maxSpeedKmh) { return "Maximumsnelheid moet tussen 30 en 120 km/h liggen." }
        return nil
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, heightMeters, widthMeters, lengthMeters, totalWeightKg, axleWeightKg, axleCount
        case maxSpeedKmh, adr, adrEnabled, hazmat, hasTrailer, engine, emission
    }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        heightMeters = try box.decode(Double.self, forKey: .heightMeters)
        widthMeters = try box.decode(Double.self, forKey: .widthMeters)
        lengthMeters = try box.decode(Double.self, forKey: .lengthMeters)
        totalWeightKg = try box.decode(Int.self, forKey: .totalWeightKg)
        axleWeightKg = try box.decode(Int.self, forKey: .axleWeightKg)
        axleCount = try box.decode(Int.self, forKey: .axleCount)
        maxSpeedKmh = try box.decode(Int.self, forKey: .maxSpeedKmh)
        adr = try box.decode(ADRTunnelCode.self, forKey: .adr)
        hazmat = try box.decodeIfPresent([HazmatLoad].self, forKey: .hazmat) ?? []
        id = try box.decodeIfPresent(String.self, forKey: .id) ?? "trekker"
        name = try box.decodeIfPresent(String.self, forKey: .name) ?? "Trekker + oplegger"
        adrEnabled = try box.decodeIfPresent(Bool.self, forKey: .adrEnabled) ?? true
        hasTrailer = try box.decodeIfPresent(Bool.self, forKey: .hasTrailer) ?? true
        engine = try box.decodeIfPresent(EngineKind.self, forKey: .engine) ?? .combustion
        emission = try box.decodeIfPresent(EmissionClass.self, forKey: .emission) ?? .euro6
    }

    public func encode(to encoder: Encoder) throws {
        var box = encoder.container(keyedBy: CodingKeys.self)
        try box.encode(id, forKey: .id)
        try box.encode(name, forKey: .name)
        try box.encode(heightMeters, forKey: .heightMeters)
        try box.encode(widthMeters, forKey: .widthMeters)
        try box.encode(lengthMeters, forKey: .lengthMeters)
        try box.encode(totalWeightKg, forKey: .totalWeightKg)
        try box.encode(axleWeightKg, forKey: .axleWeightKg)
        try box.encode(axleCount, forKey: .axleCount)
        try box.encode(maxSpeedKmh, forKey: .maxSpeedKmh)
        try box.encode(adr, forKey: .adr)
        try box.encode(adrEnabled, forKey: .adrEnabled)
        try box.encode(hazmat, forKey: .hazmat)
        try box.encode(hasTrailer, forKey: .hasTrailer)
        try box.encode(engine, forKey: .engine)
        try box.encode(emission, forKey: .emission)
    }
}

public struct VehicleLibrary: Codable, Equatable, Sendable {
    public var activeID: String
    public var profiles: [VehicleProfile]

    public init(activeID: String, profiles: [VehicleProfile]) {
        self.activeID = activeID
        self.profiles = profiles
    }

    public static let standard = VehicleLibrary(activeID: VehicleProfile.standard.id, profiles: VehicleProfile.presets)

    public func active() -> VehicleProfile {
        profiles.first { $0.id == activeID } ?? profiles.first ?? .standard
    }
}
