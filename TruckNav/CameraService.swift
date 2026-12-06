import Foundation
import TruckNavCore

enum CameraServiceError: Error {
    case throttled
    case tooLarge
    case failed
}

struct StoredCameraArea: Codable {
    var south: Double
    var west: Double
    var north: Double
    var east: Double
    var fetchedAt: Date
    var cameras: [SpeedCamera]
}

struct CameraDisk: Codable {
    var areas: [StoredCameraArea]
    var queryTimes: [Date]
}

final class CameraService {
    private let ttl: TimeInterval = 7 * 24 * 3600
    private let minGap: TimeInterval = 90
    private let dailyCap = 20
    private var disk: CameraDisk

    init() {
        disk = AppFiles.load("cameras.json", as: CameraDisk.self) ?? CameraDisk(areas: [], queryTimes: [])
        OverpassBudget.seed(disk.queryTimes)
    }

    func covering(_ box: CameraBox, now: Date = Date()) -> [SpeedCamera]? {
        disk.areas.first { area in
            now.timeIntervalSince(area.fetchedAt) < ttl
                && area.south <= box.south + 0.01
                && area.west <= box.west + 0.01
                && area.north >= box.north - 0.01
                && area.east >= box.east - 0.01
        }?.cameras
    }

    func cameras(intersecting box: CameraBox, now: Date = Date()) -> [SpeedCamera] {
        let fresh = disk.areas.filter { area in
            now.timeIntervalSince(area.fetchedAt) < ttl && overlaps(area, box)
        }
        var seen = Set<String>()
        return fresh.flatMap(\.cameras).filter { seen.insert($0.id).inserted }
    }

    func permission(now: Date = Date()) -> String? {
        let recent = disk.queryTimes.filter { now.timeIntervalSince($0) < 24 * 3600 }
        if recent.count >= dailyCap {
            return "Het daglimiet voor nieuwe flitser-verzoeken is bereikt. Opgeslagen flitsers blijven in gebruik."
        }
        if let last = recent.max(), now.timeIntervalSince(last) < minGap {
            return nil
        }
        return nil
    }

    func mayFetch(now: Date = Date()) -> Bool {
        OverpassBudget.mayFetch(now: now)
    }

    func atDailyLimit(now: Date = Date()) -> Bool {
        OverpassBudget.atDailyLimit(now: now)
    }

    func fetch(_ box: CameraBox) async throws -> [SpeedCamera] {
        guard box.latSpan < 1.0, box.lonSpan < 1.0 else { throw CameraServiceError.tooLarge }
        var request = URLRequest(url: URL(string: "https://overpass-api.de/api/interpreter")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 40
        request.setValue("FKNDNavi/1.0 (persoonlijke vrachtwagen-navigatie, een toestel)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        var form = URLComponents()
        form.queryItems = [URLQueryItem(name: "data", value: OverpassCameras.query(box))]
        request.httpBody = Data((form.percentEncodedQuery ?? "").utf8)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw CameraServiceError.failed
        }
        rememberQuery()
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 429 { throw CameraServiceError.throttled }
        guard (200...299).contains(status) else { throw CameraServiceError.failed }
        let cameras = try OverpassCameras.parse(data)
        store(box, cameras: cameras)
        return cameras
    }

    private func rememberQuery(now: Date = Date()) {
        OverpassBudget.record(now: now)
        disk.queryTimes.append(now)
        disk.queryTimes = disk.queryTimes.filter { now.timeIntervalSince($0) < 24 * 3600 }
        AppFiles.save(disk, name: "cameras.json")
    }

    private func store(_ box: CameraBox, cameras: [SpeedCamera], now: Date = Date()) {
        disk.areas.removeAll { area in
            abs(area.south - box.south) < 0.02 && abs(area.west - box.west) < 0.02
        }
        disk.areas.append(StoredCameraArea(
            south: box.south, west: box.west, north: box.north, east: box.east,
            fetchedAt: now, cameras: cameras
        ))
        disk.areas = disk.areas.filter { now.timeIntervalSince($0.fetchedAt) < ttl }
        if disk.areas.count > 30 {
            disk.areas = Array(disk.areas.suffix(30))
        }
        AppFiles.save(disk, name: "cameras.json")
    }

    private func overlaps(_ area: StoredCameraArea, _ box: CameraBox) -> Bool {
        area.south <= box.north && area.north >= box.south && area.west <= box.east && area.east >= box.west
    }
}
