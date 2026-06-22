import Foundation
import Testing
@testable import ModelsUsageKit

@Suite("CodexSource")
struct CodexSourceTests {

    private let root = URL(fileURLWithPath: "/codex/sessions")

    private func store(lines: [String], modified: String) -> InMemorySessionLogStore {
        let file = LogFile(
            url: root.appendingPathComponent("2026/06/20/rollout-x.jsonl"),
            modified: DateMath.parseTimestamp(modified)!,
            size: 456)
        return InMemorySessionLogStore(entries: [.init(file: file, lines: lines)])
    }

    private let meta =
        #"{"timestamp":"2026-06-20T09:00:00.000Z","type":"session_meta","payload":{"id":"x","timestamp":"2026-06-20T09:00:00.000Z","model":"gpt-5.3-codex"}}"#
    private let count1 =
        #"{"timestamp":"2026-06-20T09:05:00.000Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":1000,"cached_input_tokens":0,"output_tokens":100,"reasoning_output_tokens":20,"total_tokens":1120},"last_token_usage":{"input_tokens":1000,"cached_input_tokens":0,"output_tokens":100,"reasoning_output_tokens":20,"total_tokens":1120},"rate_limits":null}}}"#
    private let count2Rated =
        #"{"timestamp":"2026-06-20T09:10:00.000Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":1500,"cached_input_tokens":100,"output_tokens":150,"reasoning_output_tokens":30,"total_tokens":1680},"last_token_usage":{"input_tokens":500,"cached_input_tokens":100,"output_tokens":50,"reasoning_output_tokens":10,"total_tokens":560},"rate_limits":{"primary":{"used_percent":42.5,"window_minutes":300,"resets_in_seconds":3600},"secondary":{"used_percent":10.0,"window_minutes":10080,"resets_in_seconds":86400}}}}}"#

    @Test
    func sumsLastTokenUsageDeltasWithSessionModel() async throws {
        let source = CodexSource(
            store: store(lines: [meta, count1, count2Rated],
                         modified: "2026-06-20T09:10:00Z"),
            root: root)
        let range = DateRange(
            from: DateMath.parseTimestamp("2026-06-20T00:00:00Z")!,
            to: DateMath.parseTimestamp("2026-06-20T23:59:59Z")!)

        let snap = await source.snapshot(range: range, granularity: .day)

        #expect(snap.series.count == 1)
        let row = try #require(snap.series.first)
        #expect(row.model == "gpt-5.3-codex")
        #expect(row.requests == 2)
        // deltas: input 1000+500, output 100+50, cached 0+100, reasoning 20+10
        #expect(row.inputTokens == 1500)
        #expect(row.outputTokens == 150)
        #expect(row.cachedTokens == 100)
        #expect(row.reasoningTokens == 30)
    }

    @Test
    func usageWindowSurfacesRateLimit() async throws {
        let source = CodexSource(
            store: store(lines: [meta, count1, count2Rated],
                         modified: "2026-06-20T09:10:00Z"),
            root: root)
        let now = DateMath.parseTimestamp("2026-06-20T09:15:00Z")!

        let window = source.usageWindow(now: now, quotaTokens: 0)

        #expect(window.rateLimitPercent == 42.5)
        #expect(window.label == "Rate limit")
        // tokens used = sum of total_tokens in the active block: 1120 + 560
        #expect(window.tokensUsed == 1680)
        #expect(window.resetEpoch == DateMath.parseTimestamp("2026-06-20T10:15:00Z"))
    }

    @Test
    func usageWindowFallsBackWhenNoRateLimit() async throws {
        let source = CodexSource(
            store: store(lines: [meta, count1], modified: "2026-06-20T09:10:00Z"),
            root: root)
        let now = DateMath.parseTimestamp("2026-06-20T09:15:00Z")!

        let window = source.usageWindow(now: now, quotaTokens: 5000)

        #expect(window.rateLimitPercent == nil)
        #expect(window.label == "5-hour window")
        #expect(window.tokensUsed == 1120)
        #expect(window.quotaTokens == 5000)
    }
}
