import Foundation
import TruckNavCore

enum TomTomServiceError: Error {
    case missingKey
    case problem(TomTomProblem)
    case offline
    case malformed
    case timedOut
}

enum TomTomService {
    static func routes(_ request: RouteRequest) async throws -> [PlannedRoute] {
        guard let url = request.url() else { throw TomTomServiceError.missingKey }
        let data = try await fetch(url)
        do {
            return try RouteResponse.parseAll(data)
        } catch RouteParseError.noRoute {
            throw TomTomServiceError.problem(.noRoute)
        } catch {
            throw TomTomServiceError.malformed
        }
    }

    static func suggest(query: String, bias: Coordinate?, apiKey: String) async throws -> [PlaceSuggestion] {
        guard let url = SearchRequest(query: query, bias: bias, apiKey: apiKey, typeahead: true).url() else {
            throw TomTomServiceError.missingKey
        }
        let data = try await fetch(url)
        do {
            return try TomTomSuggestions.parse(data)
        } catch {
            throw TomTomServiceError.malformed
        }
    }

    static func search(query: String, bias: Coordinate?, apiKey: String) async throws -> [Place] {
        guard let url = SearchRequest(query: query, bias: bias, apiKey: apiKey).url() else {
            throw TomTomServiceError.missingKey
        }
        let data = try await fetch(url)
        do {
            return try SearchResponse.parse(data)
        } catch {
            throw TomTomServiceError.malformed
        }
    }

    private static func fetch(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("TruckNav/1.0", forHTTPHeaderField: "User-Agent")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch let error as URLError where error.code == .timedOut {
            throw TomTomServiceError.timedOut
        } catch {
            throw TomTomServiceError.offline
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if let problem = TomTomProblem.classify(status: status, body: data) {
            throw TomTomServiceError.problem(problem)
        }
        guard (200...299).contains(status) else { throw TomTomServiceError.problem(.other) }
        return data
    }
}
