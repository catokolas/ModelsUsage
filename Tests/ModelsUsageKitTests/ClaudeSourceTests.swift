import Foundation
import Testing
@testable import ModelsUsageKit

@Suite("ClaudeSource")
struct ClaudeSourceTests {

    private let root = URL(fileURLWithPath: "/claude/projects")

    private func store(lines: [String], modified: String) -> InMemorySessionLogStore {
        let file = LogFile(
            url: root.appendingPathComponent("proj/session.jsonl"),
            modified: DateMath.parseTimestamp(modified)!,
            size: 123)
        return InMemorySessionLogStore(entries: [.init(file: file, lines: lines)])
    }

    private let lines = [
        #"{"timestamp":"2026-06-20T10:00:00.000Z","message":{"role":"assistant","model":"claude-3-opus","usage":{"input_tokens":100,"output_tokens":50,"cache_read_input_tokens":10,"cache_creation_input_tokens":4}}}"#,
        #"{"timestamp":"2026-06-20T11:00:00.000Z","message":{"role":"assistant","model":"claude-3-opus","usage":{"input_tokens":200,"output_tokens":80}}}"#,
        #"{"timestamp":"2026-06-19T09:00:00.000Z","message":{"role":"assistant","model":"claude-3-haiku","usage":{"input_tokens":10,"output_tokens":5}}}"#,
        // Non-assistant + no-usage lines must be ignored.
        #"{"timestamp":"2026-06-20T12:00:00.000Z","message":{"role":"user","content":"hi"}}"#,
        #"{"type":"summary","summary":"unrelated"}"#,
    ]

    @Test
    func aggregatesByDayAndModel() async throws {
        let source = ClaudeSource(
            store: store(lines: lines, modified: "2026-06-20T12:00:00Z"), root: root)
        let range = DateRange(
            from: DateMath.parseTimestamp("2026-06-19T00:00:00Z")!,
            to: DateMath.parseTimestamp("2026-06-20T23:59:59Z")!)

        let snap = await source.snapshot(range: range, granularity: .day)

        #expect(snap.series.count == 2)
        let opus = try #require(snap.series.first { $0.model == "claude-3-opus" })
        #expect(opus.date == "2026-06-20")
        #expect(opus.requests == 2)
        #expect(opus.inputTokens == 300)
        #expect(opus.outputTokens == 130)
        #expect(opus.cachedTokens == 14)
        #expect(snap.totals.inputTokens == 310)
    }

    @Test
    func sessionWindowIsCostWeighted() async throws {
        let source = ClaudeSource(
            store: store(lines: lines, modified: "2026-06-20T12:00:00Z"), root: root)
        let now = DateMath.parseTimestamp("2026-06-20T11:30:00Z")!

        let window = source.sessionWindow(now: now, quotaTokens: 1000)

        // Only the two 06-20 messages fall in the scan window; the 06-19
        // one is >24h back. weighted = (100+50+1.25*4+0.1*10) + (200+80)
        //                            = 156 + 280 = 436
        #expect(window.tokensUsed == 436)
        #expect(window.lastModel == "claude-3-opus")
        #expect(window.quotaTokens == 1000)
        #expect(window.resetEpoch == DateMath.parseTimestamp("2026-06-20T15:00:00Z"))
    }

    @Test
    func sessionWindowWeightsByModel() async throws {
        // Same cost-weighted tokens, different models: Opus counts at full
        // weight, Sonnet at 0.2, Haiku at 1/15.
        let lines = [
            #"{"timestamp":"2026-06-20T10:00:00.000Z","message":{"role":"assistant","model":"claude-opus-4-8","usage":{"input_tokens":1000}}}"#,
            #"{"timestamp":"2026-06-20T10:05:00.000Z","message":{"role":"assistant","model":"claude-sonnet-4-6","usage":{"input_tokens":1000}}}"#,
            #"{"timestamp":"2026-06-20T10:10:00.000Z","message":{"role":"assistant","model":"claude-haiku-4-5","usage":{"input_tokens":1500}}}"#,
        ]
        let source = ClaudeSource(
            store: store(lines: lines, modified: "2026-06-20T11:00:00Z"), root: root)
        let now = DateMath.parseTimestamp("2026-06-20T11:00:00Z")!

        let window = source.sessionWindow(now: now, quotaTokens: 10_000)

        // 1000·1.0 + 1000·0.2 + 1500·(1/15) = 1000 + 200 + 100 = 1300
        #expect(window.tokensUsed == 1300)
        #expect(window.lastModel == "claude-haiku-4-5")
    }

    @Test
    func sessionWindowAnchorsResetToFirstMessage() async throws {
        // Block is anchored to the first message (10:42), not the top of the
        // hour: Claude clocks the reset from first activity. Reset = 15:42.
        let lines = [
            #"{"timestamp":"2026-06-20T10:42:00.000Z","message":{"role":"assistant","model":"claude-opus-4-8","usage":{"input_tokens":100}}}"#,
        ]
        let source = ClaudeSource(
            store: store(lines: lines, modified: "2026-06-20T11:00:00Z"), root: root)
        let now = DateMath.parseTimestamp("2026-06-20T11:00:00Z")!

        let window = source.sessionWindow(now: now, quotaTokens: 1000)

        #expect(window.resetEpoch == DateMath.parseTimestamp("2026-06-20T15:42:00Z"))
    }

    @Test
    func emptyLogsGiveIdleWindow() async throws {
        let source = ClaudeSource(
            store: InMemorySessionLogStore(entries: []), root: root)
        let window = source.sessionWindow(
            now: DateMath.parseTimestamp("2026-06-20T11:30:00Z")!, quotaTokens: 0)
        #expect(window.tokensUsed == 0)
        #expect(window.resetEpoch == nil)
        #expect(window.quotaTokens == nil)
    }
}
