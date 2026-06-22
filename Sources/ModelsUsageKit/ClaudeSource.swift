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
    public func sessionWindow(now: Date = Date(), quotaTokens: Int) -> UsageWindow {
        let block = Self.block
        let nowEpoch = now.timeIntervalSince1970
        let scanCutoff = nowEpoch - (2 * block) - 3600
        let mtimeCutoff = Date(timeIntervalSince1970: scanCutoff - 3600)

        struct Msg { var epoch: Double; var tokens: Double; var model: String? }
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
                msgs.append(Msg(epoch: epoch, tokens: tokens, model: msg.model))
            }
        }

        let quota = quotaTokens > 0 ? quotaTokens : nil
        guard !msgs.isEmpty else {
            return UsageWindow(quotaTokens: quota, label: "5-hour window")
        }
        msgs.sort { $0.epoch < $1.epoch }

        var blockStart = msgs[0].epoch
        for m in msgs where m.epoch >= blockStart + block { blockStart = m.epoch }
        let resetEpoch = blockStart + block

        if nowEpoch >= resetEpoch {
            return UsageWindow(quotaTokens: quota, label: "5-hour window")
        }

        var used = 0.0
        var lastModel: String?
        for m in msgs where m.epoch >= blockStart {
            used += m.tokens
            if let model = m.model { lastModel = model }
        }
        return UsageWindow(
            tokensUsed: Int(used.rounded()),
            quotaTokens: quota,
            resetEpoch: Date(timeIntervalSince1970: resetEpoch),
            lastModel: lastModel,
            label: "5-hour window")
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
