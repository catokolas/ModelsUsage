import Foundation

/// UTC date arithmetic shared by the sources and the summary builder.
/// Everything is computed in UTC so day/week/month boundaries match the
/// `Z`-suffixed timestamps the Claude and Codex logs (and the KIX API)
/// use, regardless of the user's local timezone.
public enum DateMath {
    /// A Gregorian calendar pinned to UTC.
    public static let utc: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        // Monday-first week, matching the Spoon's "this week" definition.
        cal.firstWeekday = 2
        return cal
    }()

    /// Parse an ISO-8601 timestamp (with or without fractional seconds)
    /// into a `Date`. Returns nil on failure.
    public static func parseTimestamp(_ s: String) -> Date? {
        if let d = isoWithFraction.date(from: s) { return d }
        if let d = isoPlain.date(from: s) { return d }
        return nil
    }

    private static let isoWithFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    /// "YYYY-MM-DD" for a date, in UTC.
    public static func isoDay(_ date: Date) -> String {
        dayFormatter.string(from: date)
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = utc
        f.timeZone = TimeZone(identifier: "UTC")!
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// Bucket a "YYYY-MM-DD" day string down to the requested granularity.
    public static func bucket(_ day: String, _ granularity: Granularity) -> String {
        String(day.prefix(granularity.datePrefixLength))
    }

    /// Start of the UTC day containing `date`.
    public static func startOfDay(_ date: Date) -> Date {
        utc.startOfDay(for: date)
    }

    /// End of the UTC day containing `date` (23:59:59.999…).
    public static func endOfDay(_ date: Date) -> Date {
        let start = startOfDay(date)
        return utc.date(byAdding: DateComponents(day: 1, second: -1), to: start) ?? date
    }

    /// Start of the UTC week (Monday) containing `date`.
    public static func startOfWeek(_ date: Date) -> Date {
        let comps = utc.dateComponents(
            [.yearForWeekOfYear, .weekOfYear], from: date)
        return utc.date(from: comps) ?? startOfDay(date)
    }

    /// Start of the UTC month containing `date`.
    public static func startOfMonth(_ date: Date) -> Date {
        let comps = utc.dateComponents([.year, .month], from: date)
        return utc.date(from: comps) ?? startOfDay(date)
    }

    /// Start of the UTC year containing `date`.
    public static func startOfYear(_ date: Date) -> Date {
        let comps = utc.dateComponents([.year], from: date)
        return utc.date(from: comps) ?? startOfDay(date)
    }
}
