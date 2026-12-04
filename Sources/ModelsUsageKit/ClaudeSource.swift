import Foundation

/// Usage source backed by Claude Code's local session logs at
/// `~/.claude/projects/<project>/*.jsonl`. Each line is a JSON event;
/// we keep assistant messages that carry a `usage` block and aggregate
/// their token counts by (day, model).
public struct ClaudeSource: UsageSource {
    public let kind: SourceKind = .claude

    private let store: any SessionLogStore
    private let root: URL
    private let cache: FileAggCache?

    public init(
        store: any SessionLogStore = FileSystemSessionLogStore(),
        root: URL? = nil,
        cache: FileAggCache? = nil
    ) {
        self.store = store
        self.root = root ?? Self.defaultRoot
        self.cache = cache
    }

    public static var defaultRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/projects", isDirectory: true)
    }

    /// 5-hour rolling block, in seconds.
    private static let block: TimeInterval = 5 * 3600

    /// Relative rate at which a model drains the 5-hour session budget,
    /// normalized to **Opus = 1.0** (so the quota stays calibrated for
    /// Opus-heavy use). Sonnet and Haiku burn it proportionally slower,
    /// tracking their per-token price ratio against Opus. Unknown models
    /// are counted at full weight so the gauge errs high rather than low.
    static func modelWeight(_ model: String?) -> Double {
        guard let m = model?.lowercased() else { return 1.0 }
        if m.contains("opus") { return 1.0 }
        if m.contains("sonnet") { return 0.2 }
        if m.contains("haiku") { return 1.0 / 15.0 }
        return 1.0
    }

    /// Anthropic list prices in **USD per million input/output tokens**.
    /// Cache rates are derived: a 5-minute cache write costs 1.25× the input
    /// rate, a 1-hour write 2×, and a cache read 0.1× (per Anthropic's
    /// published cache multipliers). Used only for the usage-based
    /// (Enterprise) spend estimate — local files carry no pricing, so this is
    /// an approximation, not a bill.
    private struct Price { var input, output: Double }

    private static func price(_ model: String?) -> Price {
        let m = model?.lowercased() ?? ""
        if m.contains("opus")   { return Price(input: 5, output: 25) }
        if m.contains("haiku")  { return Price(input: 1, output: 5) }
        // Sonnet is the default for anything unrecognized (mid-range).
        return Price(input: 3, output: 15)
    }

    /// Estimated USD cost of a single assistant message from its raw token
    /// counts and model (list price, not the Opus-normalized weight). Cache
    /// writes are split by TTL: 5-minute writes bill at 1.25× input, 1-hour
    /// writes at 2× — Claude Code uses 1-hour cache heavily, so the split
    /// matters (lumping them at one rate is off by ~1.6× on the write line).
    static func messageCostUSD(
        model: String?, input: Int, output: Int,
        cacheWrite5m: Int, cacheWrite1h: Int, cacheRead: Int
    ) -> Double {
        let p = price(model)
        return (Double(input) * p.input
            + Double(output) * p.output
            + Double(cacheWrite5m) * p.input * 1.25
            + Double(cacheWrite1h) * p.input * 2.0
            + Double(cacheRead) * p.input * 0.1) / 1_000_000
    }

    // MARK: - Wire format

    private struct Line: Decodable {
        var timestamp: String?
        var message: Message?
        struct Message: Decodable {
            var role: String?
            var model: String?
            var usage: Usage?
        }
        struct Usage: Decodable {
            var inputTokens: Int?
            var outputTokens: Int?
            var cacheReadInputTokens: Int?
            var cacheCreationInputTokens: Int?
            /// Per-TTL breakdown of cache-creation tokens, when present.
            /// Absent on older logs — fall back to `cacheCreationInputTokens`.
            var cacheCreation: CacheCreation?
            struct CacheCreation: Decodable {
                var ephemeral5mInputTokens: Int?
                var ephemeral1hInputTokens: Int?
                // `.convertFromSnakeCase` maps the digit-led segments to a
                // capital letter — `ephemeral_5m_input_tokens` becomes
                // `ephemeral5MInputTokens` — so the auto-synthesized keys
                // miss. Pin them to the converted form explicitly.
                enum CodingKeys: String, CodingKey {
                    case ephemeral5mInputTokens = "ephemeral5MInputTokens"
                    case ephemeral1hInputTokens = "ephemeral1HInputTokens"
                }
            }
        }
    }

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    // MARK: - UsageSource

    public func snapshot(
        range: DateRange,
        granularity: Granularity
    ) async -> SourceSnapshot {
        let files = store.files(root: root, nameContains: "", suffix: ".jsonl")

        // Sum day rows across all files, then filter to the range.
        var dayAgg: [String: UsageRow] = [:]
        for file in files where file.modified >= range.from {
            for row in dayRows(for: file) {
                dayAgg[row.id, default: UsageRow(date: row.date, model: row.model)].add(row)
            }
        }
        cache?.flush()

        let fromDay = DateMath.isoDay(range.from)
        let toDay = DateMath.isoDay(range.to)

        var bucketed: [String: UsageRow] = [:]
        var byModelAgg: [String: UsageRow] = [:]
        for row in dayAgg.values where row.date >= fromDay && row.date <= toDay {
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
            kind: .claude,
            series: series,
            byModel: byModel,
            totals: UsageTotals.summing(series),
            from: range.from,
            to: range.to,
            granularity: granularity)
    }

    /// Cost- and model-weighted 5-hour rolling window card.
    /// Per message: `weighted = input + output + 1.25·cacheCreation +
    /// 0.1·cacheRead`, then scaled by `modelWeight(model)` so Opus, Sonnet,
    /// and Haiku drain the budget at their real relative rates. The block is
    /// anchored to its first message — matching Claude's session reset, which
    /// is measured from first activity, not the top of the hour.
    public func sessionWindow(
        now: Date = Date(), quotaTokens: Int, account: ClaudeAccount = .unknown
    ) -> UsageWindow {
        let block = Self.block
        let nowEpoch = now.timeIntervalSince1970
        let scanCutoff = nowEpoch - (2 * block) - 3600
        let mtimeCutoff = Date(timeIntervalSince1970: scanCutoff - 3600)

        struct Msg { var epoch: Double; var tokens: Double; var cost: Double; var model: String? }
        var msgs: [Msg] = []

        for file in store.files(root: root, nameContains: "", suffix: ".jsonl")
        where file.modified >= mtimeCutoff {
            for line in store.lines(of: file.url) {
                guard line.contains("assistant"), line.contains("usage") else { continue }
                guard let data = line.data(using: .utf8),
                      let evt = try? Self.decoder.decode(Line.self, from: data),
                      let msg = evt.message, msg.role == "assistant",
                      let usage = msg.usage, let ts = evt.timestamp,
                      let date = DateMath.parseTimestamp(ts)
                else { continue }
                let epoch = date.timeIntervalSince1970
                guard epoch >= scanCutoff else { continue }
                let costTokens =
                    Double(usage.inputTokens ?? 0)
                    + Double(usage.outputTokens ?? 0)
                    + 1.25 * Double(usage.cacheCreationInputTokens ?? 0)
                    + 0.1 * Double(usage.cacheReadInputTokens ?? 0)
                let tokens = costTokens * Self.modelWeight(msg.model)
                // Split cache writes by TTL when the log carries the
                // breakdown; otherwise treat the flat total as 5-minute.
                let write5m = usage.cacheCreation?.ephemeral5mInputTokens
                    ?? usage.cacheCreationInputTokens ?? 0
                let write1h = usage.cacheCreation?.ephemeral1hInputTokens ?? 0
                let cost = Self.messageCostUSD(
                    model: msg.model,
                    input: usage.inputTokens ?? 0,
                    output: usage.outputTokens ?? 0,
                    cacheWrite5m: write5m,
                    cacheWrite1h: write1h,
                    cacheRead: usage.cacheReadInputTokens ?? 0)
                msgs.append(Msg(epoch: epoch, tokens: tokens, cost: cost, model: msg.model))
            }
        }

        // Usage-based Enterprise seats have no 5h cap — ignore the
        // configured quota so the card shows raw usage + estimated spend
        // instead of a meaningless percentage. Seat-based plans (Pro, Max,
        // Team, Enterprise Standard/Premium/Education) and unknown accounts
        // keep the configured quota gauge.
        let usageBased = !account.hasSessionLimits
        let quota = (!usageBased && quotaTokens > 0) ? quotaTokens : nil
        let badge = account.badgeText
        // The rolling 5-hour bucketing itself still applies in both modes —
        // only the label changes, since "window" implies a fixed cap that
        // usage-based (Enterprise) accounts don't have.
        let label = usageBased ? "Usage-based" : "5-hour window"

        guard !msgs.isEmpty else {
            return UsageWindow(quotaTokens: quota, planLabel: badge, label: label)
        }
        msgs.sort { $0.epoch < $1.epoch }

        var blockStart = msgs[0].epoch
        for m in msgs where m.epoch >= blockStart + block { blockStart = m.epoch }
        let resetEpoch = blockStart + block

        if nowEpoch >= resetEpoch {
            return UsageWindow(quotaTokens: quota, planLabel: badge, label: label)
        }

        var used = 0.0
        var cost = 0.0
        var lastModel: String?
        for m in msgs where m.epoch >= blockStart {
            used += m.tokens
            cost += m.cost
            if let model = m.model { lastModel = model }
        }
        return UsageWindow(
            tokensUsed: Int(used.rounded()),
            quotaTokens: quota,
            resetEpoch: Date(timeIntervalSince1970: resetEpoch),
            lastModel: lastModel,
            planLabel: badge,
            costUSD: usageBased ? cost : nil,
            label: label)
    }

    // MARK: - Per-file day aggregate

    private func dayRows(for file: LogFile) -> [UsageRow] {
        if let cached = cache?.cached(for: file) { return cached }

        var agg: [String: UsageRow] = [:]
        for line in store.lines(of: file.url) {
            guard line.contains("assistant"), line.contains("usage") else { continue }
            guard let data = line.data(using: .utf8),
                  let evt = try? Self.decoder.decode(Line.self, from: data),
                  let msg = evt.message, msg.role == "assistant",
                  let usage = msg.usage, let ts = evt.timestamp
            else { continue }
            let day = String(ts.prefix(10))
            let model = msg.model ?? "unknown"
            let key = day + "\u{0}" + model
            var row = agg[key] ?? UsageRow(date: day, model: model)
            row.requests += 1
            row.inputTokens += usage.inputTokens ?? 0
            row.outputTokens += usage.outputTokens ?? 0
            row.cachedTokens += (usage.cacheReadInputTokens ?? 0)
                + (usage.cacheCreationInputTokens ?? 0)
            agg[key] = row
        }
        let rows = Array(agg.values)
        cache?.store(rows, for: file)
        return rows
    }
}
