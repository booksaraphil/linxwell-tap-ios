import Foundation

/// Date and number formatting helpers shared across screens.
enum Formatting {
    private static let isoWithFraction: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let isoPlain: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static let dayOnly: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    /// Parses ISO-8601 timestamps with or without fractional seconds, or plain `yyyy-MM-dd`.
    static func date(from string: String?) -> Date? {
        guard let string, !string.isEmpty else { return nil }
        if let date = isoWithFraction.date(from: string) { return date }
        if let date = isoPlain.date(from: string) { return date }
        // Postgres timestamps sometimes omit the "T" separator.
        let normalised = string.replacingOccurrences(of: " ", with: "T")
        if let date = isoWithFraction.date(from: normalised) ?? isoPlain.date(from: normalised) { return date }
        return dayOnly.date(from: String(string.prefix(10)))
    }

    /// "5 minutes ago" — equivalent to date-fns `formatDistanceToNow(..., { addSuffix: true })`.
    static func relative(_ string: String?) -> String {
        guard let date = date(from: string) else { return "" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: .now)
    }

    /// "4 Nov 2026"
    static func mediumDate(_ string: String?) -> String {
        guard let date = date(from: string) else { return "" }
        return date.formatted(date: .abbreviated, time: .omitted)
    }

    /// "4 Nov 2026, 14:30"
    static func dateTime(_ string: String?) -> String {
        guard let date = date(from: string) else { return "" }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    /// "4 Nov"
    static func dayMonth(_ date: Date = .now) -> String {
        date.formatted(.dateTime.day().month(.abbreviated))
    }

    /// Formats minor units (pence/cents) as currency, e.g. 1999 GBP → "£19.99".
    static func currency(minorUnits: Int, code: String = "GBP") -> String {
        let amount = Double(minorUnits) / 100
        return amount.formatted(.currency(code: code.uppercased()))
    }

    /// Formats a major-unit price (e.g. 12.5 → "£12.50").
    static func price(_ amount: Double, code: String = "GBP") -> String {
        amount.formatted(.currency(code: code))
    }
}

extension String {
    /// Trimmed of surrounding whitespace and newlines.
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    /// nil when empty after trimming.
    var nilIfBlank: String? {
        let value = trimmed
        return value.isEmpty ? nil : value
    }

    /// Percent-encodes for safe use as a URL query value.
    var queryEncoded: String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+?#")
        return addingPercentEncoding(withAllowedCharacters: allowed) ?? self
    }

    /// Uppercases the first character ("not_great" → "Not_great").
    var capitalizedFirst: String {
        prefix(1).uppercased() + dropFirst()
    }
}

/// Builds `path?key=value&...`, skipping nil values and percent-encoding values.
func queryPath(_ path: String, _ items: [(String, String?)]) -> String {
    let query = items.compactMap { key, value in value.map { "\(key)=\($0.queryEncoded)" } }
    return query.isEmpty ? path : "\(path)?\(query.joined(separator: "&"))"
}
