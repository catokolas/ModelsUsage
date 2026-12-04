import Foundation

/// Usage source backed by the KIX Models Manager HTTP API.
///
/// GETs `<baseURL><usagePath>` with `Authorization: Bearer <token>` and
/// query parameters `granularity`, `from`, `to`, and repeated `key=`,
/// decoding the `{ series[], by_model[], keys[], rlimits[] }` response.
/// `rlimits` is absent from older servers and decodes as empty.
public struct KixSource: UsageSource {
    public let kind: SourceKind = .kix

    private let client: any HTTPClient
    private let config: @Sendable () -> KixSettings
    private let token: @Sendable () -> String?

    public init(
        client: any HTTPClient,
        config: @escaping @Sendable () -> KixSettings,
        token: @escaping @Sendable () -> String?
    ) {
        self.client = client
        self.config = config
        self.token = token
    }

    // MARK: - Wire format

    private struct Response: Decodable {
        var keys: [String]?
        var series: [Row]?
        var byModel: [Row]?
        var rlimits: [Rlimit]?
    }

    /// One entry of `rlimits`. Timestamps stay strings here and are
    /// parsed by `DateMath.parseTimestamp`, which accepts the server's
    /// `+01:00`-style offsets.
    private struct Rlimit: Decodable {
        var ownerUsername: String?
        var period: String?
        var windowStart: String?
        var windowEnd: String?
        var costUsedUsd: Double?
        var costLimitUsd: Double?
        var requestsUsed: Int?
        var requestsLimit: Int?
        var exceeded: Bool?
    }

    private struct Row: Decodable {
        var date: String?
        var model: String?
        var requests: Int?
        var inputTokens: Int?
        var outputTokens: Int?
        var cachedTokens: Int?
        var reasoningTokens: Int?
        var cacheWriteTokens: Int?
        /// `cost_usd` — note the spelling: `.convertFromSnakeCase` maps it
        /// to `costUsd`, not `costUSD`.
        var costUsd: Double?
    }

    // MARK: - UsageSource

    public func snapshot(
        range: DateRange,
        granularity: Granularity
    ) async -> SourceSnapshot {
        do {
            let response = try await fetch(range: range, granularity: granularity)
            let series = (response.series ?? []).map { mapRow($0, granularity: granularity) }
            let byModel = (response.byModel ?? []).map {
                UsageRow(
                    date: "",
                    model: $0.model ?? "unknown",
                    requests: $0.requests ?? 0,
                    inputTokens: $0.inputTokens ?? 0,
                    outputTokens: $0.outputTokens ?? 0,
                    cachedTokens: $0.cachedTokens ?? 0,
                    reasoningTokens: $0.reasoningTokens ?? 0,
                    cacheWriteTokens: $0.cacheWriteTokens ?? 0,
                    costUSD: $0.costUsd ?? 0)
            }
            return SourceSnapshot(
                kind: .kix,
                series: series.sorted { ($0.date, $0.model) < ($1.date, $1.model) },
                byModel: byModel.sorted { $0.billedTokens > $1.billedTokens },
                totals: UsageTotals.summing(series),
                from: range.from,
                to: range.to,
                granularity: granularity,
                rlimits: (response.rlimits ?? []).compactMap(Self.mapRlimit))
        } catch let error as SourceError {
            return .failed(.kix, range: range, granularity: granularity,
                           error: error.message)
        } catch {
            return .failed(.kix, range: range, granularity: granularity,
                           error: String(describing: error))
        }
    }

    /// A "today so far" window card from the API (billed tokens today).
    public func todayWindow(now: Date = Date()) async -> UsageWindow? {
        let range = DateRange(
            from: DateMath.startOfDay(now), to: DateMath.endOfDay(now))
        guard let response = try? await fetch(range: range, granularity: .day)
        else { return nil }
        let rows = (response.series ?? []).map { mapRow($0, granularity: .day) }
        let totals = UsageTotals.summing(rows)
        let topModel = rows.max { $0.billedTokens < $1.billedTokens }?.model
        return UsageWindow(
            tokensUsed: totals.inputTokens + totals.outputTokens,
            quotaTokens: nil,
            resetEpoch: DateMath.endOfDay(now),
            lastModel: topModel,
            costUSD: totals.costUSD > 0 ? totals.costUSD : nil,
            limits: (response.rlimits ?? []).compactMap(Self.mapRlimit).filter(\.isOwn),
            label: "Today")
    }

    // MARK: - Helpers

    private struct SourceError: Error { let message: String }

    private func fetch(
        range: DateRange,
        granularity: Granularity
    ) async throws -> Response {
        guard let key = token(), !key.isEmpty else {
            throw SourceError(message: "Missing API token. Set it in Settings.")
        }
        let cfg = config()
        guard let url = buildURL(cfg: cfg, range: range, granularity: granularity)
        else { throw SourceError(message: "Invalid KIX base URL: \(cfg.baseURL)") }

        let (data, status) = try await client.get(
            url: url,
            headers: ["Authorization": "Bearer \(key)"],
            timeout: 10)
        guard (200...299).contains(status) else {
            let snippet = String(data: data.prefix(200), encoding: .utf8) ?? ""
            throw SourceError(message: "HTTP \(status)\(snippet.isEmpty ? "" : ": \(snippet)")")
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        do {
            return try decoder.decode(Response.self, from: data)
        } catch {
            throw SourceError(message: "Failed to parse JSON response")
        }
    }

    private func buildURL(
        cfg: KixSettings,
        range: DateRange,
        granularity: Granularity
    ) -> URL? {
        let base = cfg.baseURL.hasSuffix("/")
            ? String(cfg.baseURL.dropLast()) : cfg.baseURL
        let path = cfg.usagePath.hasPrefix("/") ? cfg.usagePath : "/" + cfg.usagePath
        guard var comps = URLComponents(string: base + path) else { return nil }
        var items = [
            URLQueryItem(name: "granularity", value: granularity.rawValue),
            URLQueryItem(name: "from", value: Self.iso(range.from)),
            URLQueryItem(name: "to", value: Self.iso(range.to)),
        ]
        for k in cfg.keys where !k.isEmpty {
            items.append(URLQueryItem(name: "key", value: k))
        }
        comps.queryItems = items
        return comps.url
    }

    private func mapRow(_ row: Row, granularity: Granularity) -> UsageRow {
        let day = row.date ?? ""
        return UsageRow(
            date: DateMath.bucket(day, granularity),
            model: row.model ?? "unknown",
            requests: row.requests ?? 0,
            inputTokens: row.inputTokens ?? 0,
            outputTokens: row.outputTokens ?? 0,
            cachedTokens: row.cachedTokens ?? 0,
            reasoningTokens: row.reasoningTokens ?? 0,
            cacheWriteTokens: row.cacheWriteTokens ?? 0,
            costUSD: row.costUsd ?? 0)
    }

    /// Map a wire entry, dropping any without a period or parseable window
    /// (a malformed entry shouldn't hide the rest of the response).
    private static func mapRlimit(_ r: Rlimit) -> ResourceLimit? {
        guard let period = r.period,
              let start = r.windowStart.flatMap(DateMath.parseTimestamp),
              let end = r.windowEnd.flatMap(DateMath.parseTimestamp)
        else { return nil }
        return ResourceLimit(
            ownerUsername: r.ownerUsername,
            period: period,
            windowStart: start,
            windowEnd: end,
            costUsedUSD: r.costUsedUsd,
            costLimitUSD: r.costLimitUsd,
            requestsUsed: r.requestsUsed,
            requestsLimit: r.requestsLimit,
            exceeded: r.exceeded ?? false)
    }

    private static func iso(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: date)
    }
}
