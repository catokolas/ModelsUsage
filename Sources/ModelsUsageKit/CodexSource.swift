import Foundation

/// Usage source backed by Codex's local rollout logs at
/// `~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl`.
///
/// The session's model comes from the `session_meta` line; usage comes
/// from `event_msg` lines whose `payload.type == "token_count"`. Each
/// carries `info.last_token_usage` (per-turn **delta**) and
/// `info.total_token_usage` (cumulative) — we sum the deltas to avoid
/// double-counting.
public struct CodexSource: UsageSource {
    public let kind: SourceKind = .codex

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
            .appendingPathComponent(".codex/sessions", isDirectory: true)
    }

    private static let block: TimeInterval = 5 * 3600

    // MARK: - Wire format

    private struct Line: Decodable {
        var timestamp: String?
        var type: String?
        var payload: Payload?

        struct Payload: Decodable {
            var type: String?
            var model: String?          // session_meta
            var info: Info?             // token_count
        }
        struct Info: Decodable {
            var lastTokenUsage: Usage?
            var totalTokenUsage: Usage?
            var rateLimits: RateLimits?
        }
        struct Usage: Decodable {
            var inputTokens: Int?
            var cachedInputTokens: Int?
            var outputTokens: Int?
            var reasoningOutputTokens: Int?
            var totalTokens: Int?
        }
        struct RateLimits: Decodable {
            var primary: Window?
            var secondary: Window?
            struct Window: Decodable {
                var usedPercent: Double?
                var windowMinutes: Double?
                var resetsInSeconds: Double?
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
        let files = store.files(root: root, nameContains: "rollout-", suffix: ".jsonl")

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
            kind: .codex,
            series: series,
            byModel: byModel,
            totals: UsageTotals.summing(series),
            from: range.from,
            to: range.to,
            granularity: granularity)
    }

    /// Current usage window. Prefers the provider `rate_limits` when the
    /// logs carry it; otherwise falls back to a rolling 5-hour token sum.
    public func usageWindow(now: Date = Date(), quotaTokens: Int) -> UsageWindow {
        let block = Self.block
        let nowEpoch = now.timeIntervalSince1970
        let scanCutoff = nowEpoch - (2 * block) - 3600
        let mtimeCutoff = Date(timeIntervalSince1970: scanCutoff - 3600)

        struct Event {
            var epoch: Double
            var tokens: Double
            var model: String?
            var rate: Line.RateLimits?
        }
        var events: [Event] = []

        for file in store.files(root: root, nameContains: "rollout-", suffix: ".jsonl")
        where file.modified >= mtimeCutoff {
            let lines = store.lines(of: file.url)
            let model = sessionModel(in: lines)
            for line in lines where line.contains("token_count") {
                guard let data = line.data(using: .utf8),
                      let evt = try? Self.decoder.decode(Line.self, from: data),
                      evt.payload?.type == "token_count",
                      let info = evt.payload?.info,
                      let ts = evt.timestamp,
                      let date = DateMath.parseTimestamp(ts)
                else { continue }
                let epoch = date.timeIntervalSince1970
                guard epoch >= scanCutoff else { continue }
                let u = info.lastTokenUsage
                let tokens = Double(
                    u?.totalTokens
                    ?? ((u?.inputTokens ?? 0) + (u?.outputTokens ?? 0)))
                events.append(Event(
                    epoch: epoch, tokens: tokens, model: model, rate: info.rateLimits))
            }
        }

        let quota = quotaTokens > 0 ? quotaTokens : nil
        guard !events.isEmpty else {
            return UsageWindow(quotaTokens: quota, label: "Usage window")
        }
        events.sort { $0.epoch < $1.epoch }

        var blockStart = events[0].epoch
        for e in events where e.epoch >= blockStart + block { blockStart = e.epoch }
        let resetEpoch = blockStart + block

        var used = 0.0
        var lastModel: String?
        for e in events where e.epoch >= blockStart {
            used += e.tokens
            if let m = e.model { lastModel = m }
        }

        // Surface provider rate-limit info from the latest event that has it.
        if let rated = events.last(where: { $0.rate?.primary?.usedPercent != nil }),
           let primary = rated.rate?.primary {
            let reset = primary.resetsInSeconds.map {
                Date(timeIntervalSince1970: nowEpoch + $0)
            } ?? Date(timeIntervalSince1970: resetEpoch)
            return UsageWindow(
                tokensUsed: Int(used.rounded()),
                quotaTokens: quota,
                resetEpoch: reset,
                lastModel: lastModel,
                rateLimitPercent: primary.usedPercent,
                label: "Rate limit")
        }

        if nowEpoch >= resetEpoch {
            return UsageWindow(quotaTokens: quota, label: "Usage window")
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

        let lines = store.lines(of: file.url)
        let model = sessionModel(in: lines)

        var agg: [String: UsageRow] = [:]
        for line in lines where line.contains("token_count") {
            guard let data = line.data(using: .utf8),
                  let evt = try? Self.decoder.decode(Line.self, from: data),
                  evt.payload?.type == "token_count",
                  let u = evt.payload?.info?.lastTokenUsage,
                  let ts = evt.timestamp
            else { continue }
            let day = String(ts.prefix(10))
            let key = day + "\u{0}" + model
            var row = agg[key] ?? UsageRow(date: day, model: model)
            row.requests += 1
            row.inputTokens += u.inputTokens ?? 0
            row.outputTokens += u.outputTokens ?? 0
            row.cachedTokens += u.cachedInputTokens ?? 0
            row.reasoningTokens += u.reasoningOutputTokens ?? 0
            agg[key] = row
        }
        let rows = Array(agg.values)
        cache?.store(rows, for: file)
        return rows
    }

    private func sessionModel(in lines: [String]) -> String {
        for line in lines where line.contains("session_meta") {
            // The discriminator for session_meta is the top-level `type`;
            // its payload carries `model` but no `type` of its own.
            guard let data = line.data(using: .utf8),
                  let evt = try? Self.decoder.decode(Line.self, from: data),
                  evt.type == "session_meta",
                  let model = evt.payload?.model
            else { continue }
            return model
        }
        return "unknown"
    }
}
