import Foundation
import Testing
@testable import ModelsUsageKit

@Suite("UsageAggregation")
struct UsageAggregationTests {

    private let daySeries = [
        UsageRow(date: "2026-06-20", model: "opus", inputTokens: 100, outputTokens: 50),
        UsageRow(date: "2026-06-19", model: "opus", inputTokens: 10, outputTokens: 5),
        UsageRow(date: "2026-05-02", model: "opus", inputTokens: 1, outputTokens: 1),
        UsageRow(date: "2026-06-20", model: "haiku", inputTokens: 7, outputTokens: 0),
    ]

    private func range(_ from: String, _ to: String) -> DateRange {
        DateRange(
            from: DateMath.parseTimestamp(from + "T00:00:00Z")!,
            to: DateMath.parseTimestamp(to + "T23:59:59Z")!)
    }

    @Test
    func filtersToRangeAndBucketsByDay() {
        let snap = UsageAggregation.snapshot(
            kind: .kix, daySeries: daySeries,
            range: range("2026-06-01", "2026-06-30"), granularity: .day)

        // The May row is excluded; 3 (day, model) buckets remain.
        #expect(snap.series.count == 3)
        #expect(snap.totals.inputTokens == 117)
        // by_model aggregates over the range: opus 110, haiku 7.
        #expect(snap.byModel.first?.model == "opus")
        #expect(snap.byModel.first?.inputTokens == 110)
    }

    @Test
    func preservesCostAndCacheWritesAcrossBuckets() {
        let rows = [
            UsageRow(date: "2026-06-19", model: "opus", inputTokens: 1,
                     cacheWriteTokens: 100, costUSD: 0.25),
            UsageRow(date: "2026-06-20", model: "opus", inputTokens: 1,
                     cacheWriteTokens: 20, costUSD: 0.1),
        ]
        let snap = UsageAggregation.snapshot(
            kind: .kix, daySeries: rows,
            range: range("2026-06-01", "2026-06-30"), granularity: .month)

        #expect(snap.series.count == 1)
        #expect(snap.series.first?.cacheWriteTokens == 120)
        #expect(snap.totals.cacheWriteTokens == 120)
        #expect(abs(snap.totals.costUSD - 0.35) < 1e-9)
        #expect(abs((snap.byModel.first?.costUSD ?? 0) - 0.35) < 1e-9)
    }

    @Test
    func bucketsByMonth() {
        let snap = UsageAggregation.snapshot(
            kind: .kix, daySeries: daySeries,
            range: range("2026-01-01", "2026-12-31"), granularity: .month)

        let opusJune = snap.series.first { $0.date == "2026-06" && $0.model == "opus" }
        #expect(opusJune?.inputTokens == 110)
        #expect(snap.series.contains { $0.date == "2026-05" })
    }

    @Test
    func carriesWindowAndError() {
        let snap = UsageAggregation.snapshot(
            kind: .kix, daySeries: [],
            range: range("2026-06-01", "2026-06-30"), granularity: .day,
            window: UsageWindow(tokensUsed: 5, label: "Today"),
            error: "HTTP 429")
        #expect(snap.window?.tokensUsed == 5)
        #expect(snap.error == "HTTP 429")
        #expect(snap.series.isEmpty)
    }
}
