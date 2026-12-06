import Foundation

public enum TomTomKeySource: Equatable, Sendable {
    case saved
    case bundled
}

public struct TomTomKeyChoice: Equatable, Sendable {
    public var key: String
    public var source: TomTomKeySource

    public init(key: String, source: TomTomKeySource) {
        self.key = key
        self.source = source
    }
}

public enum TomTomKeyResolver {
    /// Saved key first. A non-empty bundled value is used only when nothing is saved.
    public static func resolve(saved: String?, bundled: String?) -> TomTomKeyChoice? {
        if let saved = nonempty(saved) {
            return TomTomKeyChoice(key: saved, source: .saved)
        }
        if let bundled = nonempty(bundled) {
            return TomTomKeyChoice(key: bundled, source: .bundled)
        }
        return nil
    }

    private static func nonempty(_ value: String?) -> String? {
        let text = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : text
    }
}
