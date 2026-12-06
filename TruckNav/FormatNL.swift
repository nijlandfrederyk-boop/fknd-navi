import Foundation

enum FormatNL {
    static func meters(_ value: Double) -> String {
        if value >= 950 {
            let kilometers = value / 1000
            if kilometers >= 10 {
                return "\(Int(kilometers.rounded())) km"
            }
            return String(format: "%.1f km", locale: Locale(identifier: "nl_NL"), kilometers)
        }
        let rounded = max(10, Int((value / 10).rounded() * 10))
        return "\(rounded) m"
    }

    static func duration(_ seconds: Int) -> String {
        let minutes = max(0, Int((Double(seconds) / 60).rounded()))
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60
        let rest = minutes % 60
        if rest == 0 { return "\(hours) u" }
        return "\(hours) u \(rest) min"
    }

    static func clock(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "nl_NL")
        formatter.timeZone = TimeZone(identifier: "Europe/Amsterdam")
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter.string(from: date)
    }

    static func decimal(_ value: Double, digits: Int) -> String {
        String(format: "%.\(digits)f", locale: Locale(identifier: "nl_NL"), value)
    }

    static func parseDecimal(_ text: String) -> Double? {
        let cleaned = text
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return Double(cleaned)
    }

    static func parseInt(_ text: String) -> Int? {
        let digits = text.filter(\.isNumber)
        return Int(digits)
    }

    static func tonnes(_ kilograms: Int) -> String {
        decimal(Double(kilograms) / 1000, digits: 1) + " t"
    }
}
