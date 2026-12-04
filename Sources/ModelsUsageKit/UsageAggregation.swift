import Foundation

/// Builds a `SourceSnapshot` for a range + granularity from a
/// **day-resolution** series (rows dated "YYYY-MM-DD"). This is the local
/// derivation step shared by every source: fetch/scan once at day
/// resolution, then re-bucket in memory for whatever the UI asks for —
/// no extra network calls or file scans when the range/granularity change.
public enum UsageAggregation {
    public static func snapshot(
        kind: SourceKind,
        daySeries: [UsageRow],
        range: DateRange,
        granularity: Granularity,
        window: UsageWindow? = nil,
        error: String? = nil,
        rlimits: [ResourceLimit] = []
    ) -> SourceSnapshot {
        let fromDay = DateMath.isoDay(range.from)
        let toDay = DateMath.isoDay(range.to)

        var bucketed: [String: UsageRow] = [:]
        var byModelAgg: [String: UsageRow] = [:]
        for row in daySeries where row.date >= fromDay && row.date <= toDay {
            let bucket = DateMath.bucket(row.date, granularity)
            let key = bucket + "\u{0}" + row.model
            bucketed[key, default: UsageRow(date: bucket, model: row.model)].add(row)
            byModelAgg[row.model, default: UsageRow(date: "", model: row.model)].add(row)
        }

        let series = Array(bucketed.values)
            .sorted { ($0.date, $0.model) < ($1.date, $1.model) }
        let byModel = Array(byModelAgg.values)
            .sorted { $0.billedTokens > $1.billedTokens }

        return SourceSnapshot(
            kind: kind,
            series: series,
            byModel: byModel,
            totals: UsageTotals.summing(series),
            from: range.from,
            to: range.to,
            granularity: granularity,
            window: window,
            error: error,
            rlimits: rlimits)
    }
}
