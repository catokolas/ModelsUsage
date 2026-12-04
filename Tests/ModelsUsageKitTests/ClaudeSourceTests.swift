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
    func messageCostUsesListPricePerModel() {
        // Opus: $5 / MTok input, output priced 5× input.
        #expect(ClaudeSource.messageCostUSD(
            model: "claude-opus-4-8", input: 1_000_000, output: 0,
            cacheWrite5m: 0, cacheWrite1h: 0, cacheRead: 0) == 5)
        // Haiku input is $1 / MTok.
        #expect(ClaudeSource.messageCostUSD(
            model: "claude-haiku-4-5", input: 1_000_000, output: 0,
            cacheWrite5m: 0, cacheWrite1h: 0, cacheRead: 0) == 1)
        // Unknown model falls back to Sonnet rates ($3 / MTok input).
        #expect(ClaudeSource.messageCostUSD(
            model: "mystery", input: 1_000_000, output: 0,
            cacheWrite5m: 0, cacheWrite1h: 0, cacheRead: 0) == 3)
    }

    @Test
    func cacheWriteTiersPriceDifferently() {
        // 1-hour cache writes bill at 2× input; 5-minute at 1.25×; reads 0.1×.
        // Opus input is $5 / MTok.
        #expect(ClaudeSource.messageCostUSD(
            model: "claude-opus-4-8", input: 0, output: 0,
            cacheWrite5m: 0, cacheWrite1h: 1_000_000, cacheRead: 0) == 10)
        #expect(ClaudeSource.messageCostUSD(
            model: "claude-opus-4-8", input: 0, output: 0,
            cacheWrite5m: 1_000_000, cacheWrite1h: 0, cacheRead: 0) == 6.25)
        #expect(ClaudeSource.messageCostUSD(
            model: "claude-opus-4-8", input: 0, output: 0,
            cacheWrite5m: 0, cacheWrite1h: 0, cacheRead: 1_000_000) == 0.5)
    }

    @Test
    func windowCostUsesOneHourCacheBreakdown() async throws {
        // A single Opus message dominated by 1-hour cache writes — the shape
        // Claude Code actually produces. Verifies the breakdown is parsed and
        // priced at the 2× tier, not lumped at 1.25×.
        let lines = [
            #"{"timestamp":"2026-06-20T10:00:00.000Z","message":{"role":"assistant","model":"claude-opus-4-8","usage":{"input_tokens":1000,"output_tokens":2000,"cache_read_input_tokens":100000,"cache_creation_input_tokens":50000,"cache_creation":{"ephemeral_5m_input_tokens":0,"ephemeral_1h_input_tokens":50000}}}}"#,
        ]
        let source = ClaudeSource(
            store: store(lines: lines, modified: "2026-06-20T11:00:00Z"), root: root)
        let now = DateMath.parseTimestamp("2026-06-20T11:00:00Z")!
        let account = ClaudeAccount(plan: .enterprise, billing: .usageBased)

        let window = source.sessionWindow(
            now: now, quotaTokens: 0, account: account)

        // 1000·5 + 2000·25 + 50000·(5·2) + 100000·(5·0.1)
        // = 5000 + 50000 + 500000 + 50000 = 605000 / 1e6 = 0.605
        let cost = try #require(window.costUSD)
        #expect(abs(cost - 0.605) < 1e-9)
    }

    @Test
    func enterpriseWindowDropsQuotaAndShowsCost() async throws {
        let source = ClaudeSource(
            store: store(lines: lines, modified: "2026-06-20T12:00:00Z"), root: root)
        let now = DateMath.parseTimestamp("2026-06-20T11:30:00Z")!
        let account = ClaudeAccount(
            plan: .enterprise, organizationName: "Acme", billing: .usageBased)

        let window = source.sessionWindow(
            now: now, quotaTokens: 1000, account: account)

        // Usage-based: the configured quota is ignored, cost is surfaced.
        #expect(window.quotaTokens == nil)
        #expect(window.fractionUsed == nil)
        #expect(window.planLabel == "Enterprise · Acme")
        #expect(window.label == "Usage-based")
        // opus, $5/$25 in/out, cache write 5m 1.25× = 6.25, read 0.1× = 0.5.
        // msg1 (100·5 + 50·25 + 4·6.25 + 10·0.5) + msg2 (200·5 + 80·25)
        // = 1780 + 3000 = 4780 / 1e6 = 0.00478
        let cost = try #require(window.costUSD)
        #expect(abs(cost - 0.00478) < 1e-9)
    }

    @Test
    func subscriptionWindowKeepsQuotaAndNoCost() async throws {
        let source = ClaudeSource(
            store: store(lines: lines, modified: "2026-06-20T12:00:00Z"), root: root)
        let now = DateMath.parseTimestamp("2026-06-20T11:30:00Z")!
        let account = ClaudeAccount(plan: .max, seatTier: "max_20x")

        let window = source.sessionWindow(
            now: now, quotaTokens: 1000, account: account)

        #expect(window.quotaTokens == 1000)
        #expect(window.costUSD == nil)
        #expect(window.planLabel == "Max")
        #expect(window.label == "5-hour window")
    }

    @Test
    func seatBasedEnterpriseKeepsQuotaAndNoCost() async throws {
        // Enterprise Education/Standard/Premium seats have a 5-hour
        // allowance like Team, unlike usage-based Enterprise.
        let source = ClaudeSource(
            store: store(lines: lines, modified: "2026-06-20T12:00:00Z"), root: root)
        let now = DateMath.parseTimestamp("2026-06-20T11:30:00Z")!
        let account = ClaudeAccount(
            plan: .enterprise, organizationName: "Acme",
            seatTier: "enterprise_higher_ed", billing: .seatBased)

        let window = source.sessionWindow(
            now: now, quotaTokens: 1000, account: account)

        #expect(window.quotaTokens == 1000)
        #expect(window.fractionUsed != nil)
        #expect(window.costUSD == nil)
        #expect(window.planLabel == "Enterprise (Education) · Acme")
        #expect(window.label == "5-hour window")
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
