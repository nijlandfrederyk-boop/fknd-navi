import CoreLocation
import Foundation
import MapKit
import TruckNavCore

enum OverpassBudget {
    private static let name = "overpass-budget.json"
    static let dailyCap = 20
    static let minGap: TimeInterval = 90

    struct Disk: Codable {
        var queryTimes: [Date]
    }

    static func times(now: Date = Date()) -> [Date] {
        let disk = AppFiles.load(name, as: Disk.self) ?? Disk(queryTimes: [])
        return disk.queryTimes.filter { now.timeIntervalSince($0) < 24 * 3600 }
    }

    static func seed(_ older: [Date], now: Date = Date()) {
        guard times(now: now).isEmpty else { return }
        let recent = older.filter { now.timeIntervalSince($0) < 24 * 3600 }
        guard !recent.isEmpty else { return }
        AppFiles.save(Disk(queryTimes: recent), name: name)
    }

    static func mayFetch(now: Date = Date()) -> Bool {
        let recent = times(now: now)
        if recent.count >= dailyCap { return false }
        if let last = recent.max(), now.timeIntervalSince(last) < minGap { return false }
        return true
    }

    static func atDailyLimit(now: Date = Date()) -> Bool {
        times(now: now).count >= dailyCap
    }

    static func record(now: Date = Date()) {
        var recent = times(now: now)
        recent.append(now)
        AppFiles.save(Disk(queryTimes: recent), name: name)
    }
}

struct StoredParkingTile: Codable {
    var key: String
    var fetchedAt: Date
    var places: [TruckPlace]
    var zones: [LowEmissionZone]
}

struct ParkingDisk: Codable {
    var tiles: [StoredParkingTile]
}

final class ParkingService {
    private let ttl: TimeInterval = 7 * 24 * 3600
    private var disk: ParkingDisk

    init() {
        disk = AppFiles.load("parkings.json", as: ParkingDisk.self) ?? ParkingDisk(tiles: [])
    }

    func tile(_ key: String, now: Date = Date()) -> StoredParkingTile? {
        disk.tiles.first { $0.key == key && now.timeIntervalSince($0.fetchedAt) < ttl }
    }

    func places(now: Date = Date()) -> [TruckPlace] {
        var seen = Set<String>()
        return disk.tiles
            .filter { now.timeIntervalSince($0.fetchedAt) < ttl }
            .flatMap(\.places)
            .filter { seen.insert($0.id).inserted }
    }

    func zones(now: Date = Date()) -> [LowEmissionZone] {
        var seen = Set<String>()
        return disk.tiles
            .filter { now.timeIntervalSince($0.fetchedAt) < ttl }
            .flatMap(\.zones)
            .filter { seen.insert($0.id).inserted }
    }

    func fetch(_ box: CameraBox, key: String) async throws -> StoredParkingTile {
        guard box.latSpan < 1.0, box.lonSpan < 1.0 else { throw CameraServiceError.tooLarge }
        var request = URLRequest(url: URL(string: "https://overpass-api.de/api/interpreter")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 40
        request.setValue("FKNDNavi/1.0 (persoonlijke vrachtwagen-navigatie, een toestel)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        var form = URLComponents()
        form.queryItems = [URLQueryItem(name: "data", value: OverpassPlaces.query(box))]
        request.httpBody = Data((form.percentEncodedQuery ?? "").utf8)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw CameraServiceError.failed
        }
        OverpassBudget.record()
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 429 { throw CameraServiceError.throttled }
        guard (200...299).contains(status) else { throw CameraServiceError.failed }
        let parsed = try OverpassPlaces.parse(data)
        let tile = StoredParkingTile(key: key, fetchedAt: Date(), places: parsed.places, zones: parsed.zones)
        store(tile)
        return tile
    }

    private func store(_ tile: StoredParkingTile, now: Date = Date()) {
        disk.tiles.removeAll { $0.key == tile.key }
        disk.tiles.append(tile)
        disk.tiles = disk.tiles.filter { now.timeIntervalSince($0.fetchedAt) < ttl }
        if disk.tiles.count > 24 { disk.tiles = Array(disk.tiles.suffix(24)) }
        AppFiles.save(disk, name: "parkings.json")
    }
}

@MainActor
final class AddressCompleter: NSObject, MKLocalSearchCompleterDelegate {
    private let completer = MKLocalSearchCompleter()
    private var latest: [MKLocalSearchCompletion] = []
    var onResults: (([PlaceSuggestion]) -> Void)?

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
        completer.pointOfInterestFilter = .includingAll
    }

    func update(fragment: String, bias: Coordinate?) {
        if let bias {
            completer.region = MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: bias.latitude, longitude: bias.longitude),
                latitudinalMeters: 80_000,
                longitudinalMeters: 80_000
            )
        }
        completer.queryFragment = fragment
    }

    func resolve(_ suggestion: PlaceSuggestion) async -> Place? {
        guard let completion = latest.first(where: { Self.identity($0) == suggestion.id }) else { return nil }
        let request = MKLocalSearch.Request(completion: completion)
        guard let response = try? await MKLocalSearch(request: request).start(),
              let item = response.mapItems.first else { return nil }
        let coordinate = item.placemark.coordinate
        let title = item.name ?? suggestion.title
        let address = suggestion.address.isEmpty ? (item.placemark.title ?? "") : suggestion.address
        return Place(
            id: suggestion.id,
            title: title,
            subtitle: address,
            coordinate: Coordinate(latitude: coordinate.latitude, longitude: coordinate.longitude)
        )
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        latest = Array(completer.results.prefix(6))
        onResults?(latest.map { item in
            PlaceSuggestion(
                id: Self.identity(item),
                title: item.title,
                address: item.subtitle,
                distanceMeters: nil,
                coordinate: nil,
                source: .apple
            )
        })
    }

    private static func identity(_ item: MKLocalSearchCompletion) -> String {
        "apple-\(item.title)-\(item.subtitle)"
    }
}
