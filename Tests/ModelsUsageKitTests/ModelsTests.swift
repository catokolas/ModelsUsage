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
    }

    @Test
    func billedTokensIsInputPlusOutput() {
        let row = UsageRow(date: "d", model: "m",
                           inputTokens: 100, outputTokens: 50, cachedTokens: 999)
        #expect(row.billedTokens == 150)
    }
}
