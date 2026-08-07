import Foundation
import Testing
@testable import ModelsUsageKit

@Suite("Models")
struct ModelsTests {

    @Test
    func hasUsageIsFalseForAllZeroRow() {
        // A request that reported no tokens counts as empty.
        let empty = UsageRow(date: "2026-06-20", model: "m", requests: 5)
        #expect(empty.hasUsage == false)
    }

    @Test
    func hasUsageIsTrueForAnyTokenKind() {
        #expect(UsageRow(date: "d", model: "m", inputTokens: 1).hasUsage)
        #expect(UsageRow(date: "d", model: "m", outputTokens: 1).hasUsage)
        #expect(UsageRow(date: "d", model: "m", cachedTokens: 1).hasUsage)
        #expect(UsageRow(date: "d", model: "m", reasoningTokens: 1).hasUsage)
        #expect(UsageRow(date: "d", model: "m", cacheWriteTokens: 1).hasUsage)
    }

    @Test
    func addAccumulatesCostAndCacheWrites() {
        var row = UsageRow(date: "d", model: "m",
                           cacheWriteTokens: 10, costUSD: 0.25)
        row.add(UsageRow(date: "d", model: "m",
                         cacheWriteTokens: 5, costUSD: 0.1))
        #expect(row.cacheWriteTokens == 15)
        #expect(abs(row.costUSD - 0.35) < 1e-9)
    }

    @Test
    func totalsSumCostAndCacheWrites() {
        let totals = UsageTotals.summing([
            UsageRow(date: "d", model: "m", cacheWriteTokens: 10, costUSD: 0.25),
            UsageRow(date: "d", model: "n", cacheWriteTokens: 5, costUSD: 0.1),
        ])
        #expect(totals.cacheWriteTokens == 15)
        #expect(abs(totals.costUSD - 0.35) < 1e-9)
    }

    @Test
    func billedTokensIsInputPlusOutput() {
        let row = UsageRow(date: "d", model: "m",
                           inputTokens: 100, outputTokens: 50, cachedTokens: 999)
        #expect(row.billedTokens == 150)
    }
}
