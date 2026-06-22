import Foundation

/// One row of the cross-source summary matrix: billed tokens for a
/// (source, model) pair across the four fixed windows.
public struct SummaryRow: Identifiable, Sendable, Equatable {
    public var source: SourceKind
    public var model: String
    public var today: Int
    public var thisWeek: Int
    public var thisMonth: Int
    public var thisYear: Int

    public init(
        source: SourceKind,
        model: String,
        today: Int = 0,
        thisWeek: Int = 0,
        thisMonth: Int = 0,
        thisYear: Int = 0
    ) {
        self.source = source
        self.model = model
        self.today = today
        self.thisWeek = thisWeek
        self.thisMonth = thisMonth
        self.thisYear = thisYear
    }

    public var id: String { source.rawValue + "\u{0}" + model }
}

/// Builds the Summary tab's Source × Model × {Today, Week, Month, Year}
/// matrix from per-source **day-resolution** series. Only the sources
/// present in `daySeriesBySource` contribute, so the model can drop
/// inactive sources simply by not including them.
public enum SummaryBuilder {
    public static func build(
        daySeriesBySource: [SourceKind: [UsageRow]],
        now: Date = Date()
    ) -> [SummaryRow] {
        let today = DateMath.isoDay(now)
        let weekStart = DateMath.isoDay(DateMath.startOfWeek(now))
        let monthStart = DateMath.isoDay(DateMath.startOfMonth(now))
        let yearStart = DateMath.isoDay(DateMath.startOfYear(now))

        var rows: [String: SummaryRow] = [:]
        for (source, series) in daySeriesBySource {
            for row in series {
                let day = row.date
                // Day rows only; ignore anything outside this year.
                guard day >= yearStart, day <= today else { continue }
                let billed = row.billedTokens
                let key = source.rawValue + "\u{0}" + row.model
                var summary = rows[key]
                    ?? SummaryRow(source: source, model: row.model)
                summary.thisYear += billed
                if day >= monthStart { summary.thisMonth += billed }
                if day >= weekStart { summary.thisWeek += billed }
                if day == today { summary.today += billed }
                rows[key] = summary
            }
        }

        return rows.values.sorted {
            if $0.thisYear != $1.thisYear { return $0.thisYear > $1.thisYear }
            if $0.source != $1.source { return $0.source.rawValue < $1.source.rawValue }
            return $0.model < $1.model
        }
    }
}
