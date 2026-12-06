import Foundation
import TruckNavCore

enum NDWService {
    static let feeds: [(name: String, url: URL)] = [
        ("actueel", URL(string: "https://opendata.ndw.nu/actueel_beeld.xml.gz")!),
        ("afsluitingen", URL(string: "https://opendata.ndw.nu/tijdelijke_verkeersmaatregelen_afsluitingen.xml.gz")!),
        ("srti", URL(string: "https://opendata.ndw.nu/veiligheidsgerelateerde_informatie_srti.xml.gz")!),
        ("bruggen", URL(string: "https://opendata.ndw.nu/planningsfeed_brugopeningen.xml.gz")!)
    ]

    /// Downloads the small current feeds. The year-long roadworks planning file is intentionally not used.
    static func fetch() async -> (events: [TrafficEvent], message: String?) {
        var combined: [String: TrafficEvent] = [:]
        var failures = 0
        for feed in feeds {
            do {
                let events = try await download(feed.url, name: feed.name)
                for event in events {
                    if let existing = combined[event.id] {
                        if existing.detail == nil, event.detail != nil {
                            combined[event.id] = event
                        }
                    } else {
                        combined[event.id] = event
                    }
                }
            } catch {
                failures += 1
            }
        }
        let message: String?
        if failures == feeds.count {
            message = "NDW is nu niet bereikbaar. Opgeslagen meldingen blijven zichtbaar."
        } else if failures > 0 {
            message = "Een deel van de NDW-feeds lukte niet. De rest is bijgewerkt."
        } else {
            message = nil
        }
        return (Array(combined.values), message)
    }

    private static func download(_ url: URL, name: String) async throws -> [TrafficEvent] {
        var request = URLRequest(url: url)
        request.timeoutInterval = 45
        request.setValue("TruckNav/1.0 (persoonlijk gebruik)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else { throw URLError(.badServerResponse) }
        let inflated = try GzipDecoder.decompress(data)
        let xml = String(decoding: inflated, as: UTF8.self)
        return await Task.detached(priority: .utility) {
            NDWParser.parse(xml: xml, feed: name)
        }.value
    }
}
