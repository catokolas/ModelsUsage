import Foundation
import Testing
@testable import ModelsUsageKit

@Suite("SummaryBuilder")
struct SummaryBuilderTests {

    // 2026-06-20 is a Saturday → week starts Monday 2026-06-15.
    private let now = DateMath.parseTimestamp("2026-06-20T12:00:00Z")!

    private func row(_ date: String, _ model: String, in: Int, out: Int) -> UsageRow {
        UsageRow(date: date, model: model, inputTokens: `in`, outputTokens: out)
    }

    @Test
    func bucketsIntoTodayWeekMonthYear() throws {
        let claude = [
            row("2026-06-20", "opus", in: 100, out: 50),  // today/week/month/year
            row("2026-06-10", "opus", in: 10, out: 0),    // month/year
            row("2026-03-01", "opus", in: 5, out: 0),     // year only
        ]
        let rows = SummaryBuilder.build(
            daySeriesBySource: [.claude: claude], now: now)

        let opus = try #require(rows.first { $0.model == "opus" })
        #expect(opus.today == 150)
        #expect(opus.thisWeek == 150)
        #expect(opus.thisMonth == 160)
        #expect(opus.thisYear == 165)
    }

    @Test
    func onlyIncludesProvidedSources() {
        let rows = SummaryBuilder.build(
            daySeriesBySource: [.claude: [row("2026-06-20", "opus", in: 1, out: 1)]],
            now: now)
        #expect(rows.allSatisfy { $0.source == .claude })
        #expect(rows.count == 1)
    }

    @Test
    func sortsByThisYearDescending() {
        let rows = SummaryBuilder.build(
            daySeriesBySource: [
                .claude: [row("2026-06-20", "small", in: 1, out: 0)],
                .codex: [row("2026-06-20", "big", in: 1000, out: 0)],
            ],
            now: now)
        #expect(rows.first?.model == "big")
    }
}
