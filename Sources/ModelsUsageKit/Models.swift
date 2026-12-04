import Foundation

/// The three usage sources the app understands.
public enum SourceKind: String, Codable, CaseIterable, Sendable, Hashable {
    case kix
    case claude
    case codex

    /// Human-facing label used in tabs, menus, and summary rows.
    public var displayName: String {
        switch self {
        case .kix:    return "KIX"
        case .claude: return "Claude Code"
        case .codex:  return "Codex"
        }
    }

    /// SF Symbol used for the tab / menu glyph.
    public var symbolName: String {
        switch self {
        case .kix:    return "server.rack"
        case .claude: return "sparkle"
        case .codex:  return "chevron.left.forwardslash.chevron.right"
        }
    }
}

/// Time bucket width for series rows.
public enum Granularity: String, Codable, CaseIterable, Sendable {
    case day
    case month
    case year

    /// Number of leading characters of a "YYYY-MM-DD" date that identify
    /// this bucket (10 = day, 7 = month, 4 = year).
    public var datePrefixLength: Int {
        switch self {
        case .day:   return 10
        case .month: return 7
        case .year:  return 4
        }
    }

    public var label: String {
        switch self {
        case .day:   return "Day"
        case .month: return "Month"
        case .year:  return "Year"
        }
    }
}

/// A single usage row: one (date-bucket, model) pair within a source.
public struct UsageRow: Codable, Equatable, Sendable, Identifiable {
    /// Bucketed date string: "YYYY-MM-DD", "YYYY-MM", or "YYYY".
    /// Empty for by-model aggregates that span the whole range.
    public var date: String
    public var model: String
    public var requests: Int
    public var inputTokens: Int
    public var outputTokens: Int
    public var cachedTokens: Int
    public var reasoningTokens: Int
    /// Tokens written to the prompt cache. Only KIX reports this.
    public var cacheWriteTokens: Int
    /// Provider-reported cost in USD. Only KIX reports this; 0 elsewhere.
    public var costUSD: Double

    public init(
        date: String,
        model: String,
        requests: Int = 0,
        inputTokens: Int = 0,
        outputTokens: Int = 0,
        cachedTokens: Int = 0,
        reasoningTokens: Int = 0,
        cacheWriteTokens: Int = 0,
        costUSD: Double = 0
    ) {
        self.date = date
        self.model = model
        self.requests = requests
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cachedTokens = cachedTokens
        self.reasoningTokens = reasoningTokens
        self.cacheWriteTokens = cacheWriteTokens
        self.costUSD = costUSD
    }

    public var id: String { date + "\u{0}" + model }

    /// Plain input + output total (excludes cache/reasoning), the headline
    /// number used in the summary matrix.
    public var billedTokens: Int { inputTokens + outputTokens }

    /// Whether the row carries any token usage at all. Rows with zero of
    /// every token kind (e.g. a request that reported no usage) are
    /// "empty" and not worth showing in the tables.
    public var hasUsage: Bool {
        inputTokens != 0 || outputTokens != 0
            || cachedTokens != 0 || reasoningTokens != 0
            || cacheWriteTokens != 0
    }

    public mutating func add(_ other: UsageRow) {
        requests += other.requests
        inputTokens += other.inputTokens
        outputTokens += other.outputTokens
        cachedTokens += other.cachedTokens
        reasoningTokens += other.reasoningTokens
        cacheWriteTokens += other.cacheWriteTokens
        costUSD += other.costUSD
    }
}

/// Aggregate counters over a set of rows.
public struct UsageTotals: Codable, Equatable, Sendable {
    public var requests: Int
    public var inputTokens: Int
    public var outputTokens: Int
    public var cachedTokens: Int
    public var reasoningTokens: Int
    public var cacheWriteTokens: Int
    public var costUSD: Double

    public init(
        requests: Int = 0,
        inputTokens: Int = 0,
        outputTokens: Int = 0,
        cachedTokens: Int = 0,
        reasoningTokens: Int = 0,
        cacheWriteTokens: Int = 0,
        costUSD: Double = 0
    ) {
        self.requests = requests
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cachedTokens = cachedTokens
        self.reasoningTokens = reasoningTokens
        self.cacheWriteTokens = cacheWriteTokens
        self.costUSD = costUSD
    }

    public static let zero = UsageTotals()

    public mutating func add(_ row: UsageRow) {
        requests += row.requests
        inputTokens += row.inputTokens
        outputTokens += row.outputTokens
        cachedTokens += row.cachedTokens
        reasoningTokens += row.reasoningTokens
        cacheWriteTokens += row.cacheWriteTokens
        costUSD += row.costUSD
    }

    /// Sum the totals of a row collection.
    public static func summing<S: Sequence>(_ rows: S) -> UsageTotals
    where S.Element == UsageRow {
        var t = UsageTotals.zero
        for r in rows { t.add(r) }
        return t
    }
}

/// A live "current usage window" for a source — drives the cards on the
/// Summary tab. Claude uses a cost-weighted 5h block; Codex uses its
/// rate-limit when present and a rolling-window sum otherwise; KIX uses
/// today's billed tokens.
public struct UsageWindow: Sendable, Equatable {
    /// Tokens consumed in the current window (may be cost-weighted).
    public var tokensUsed: Int
    /// Configured cap, or nil when no quota is set.
    public var quotaTokens: Int?
    /// When the window resets (countdown target), or nil if idle / unknown.
    public var resetEpoch: Date?
    /// Most recent model seen in the window.
    public var lastModel: String?
    /// Percent of the provider rate-limit consumed (Codex only, 0...100),
    /// when the logs carry a `rate_limits` block.
    public var rateLimitPercent: Double?
    /// Plan/org badge for the card, e.g. "Enterprise · University of Bergen".
    /// Nil when the plan is unknown (Claude only).
    public var planLabel: String?
    /// Estimated USD spent in the window. Set for usage-based (Enterprise)
    /// Claude accounts, where a fixed quota gauge would be meaningless.
    public var costUSD: Double?
    /// The user's own server-side resource limits (KIX only), shown as
    /// extra gauges on the card. Empty when none apply.
    public var limits: [ResourceLimit]
    /// Short descriptor, e.g. "5-hour window".
    public var label: String

    public init(
        tokensUsed: Int = 0,
        quotaTokens: Int? = nil,
        resetEpoch: Date? = nil,
        lastModel: String? = nil,
        rateLimitPercent: Double? = nil,
        planLabel: String? = nil,
        costUSD: Double? = nil,
        limits: [ResourceLimit] = [],
        label: String = ""
    ) {
        self.limits = limits
        self.tokensUsed = tokensUsed
        self.quotaTokens = quotaTokens
        self.resetEpoch = resetEpoch
        self.lastModel = lastModel
        self.rateLimitPercent = rateLimitPercent
        self.planLabel = planLabel
        self.costUSD = costUSD
        self.label = label
    }

    /// Fraction of quota used in 0...1, or nil when no quota is configured.
    public var fractionUsed: Double? {
        guard let q = quotaTokens, q > 0 else { return nil }
        return min(1.0, Double(tokensUsed) / Double(q))
    }
}

/// The result of querying one source over a date range.
public struct SourceSnapshot: Sendable, Equatable {
    public var kind: SourceKind
    /// Rows bucketed at the requested granularity (date + model).
    public var series: [UsageRow]
    /// Rows aggregated by model across the whole range (date == "").
    public var byModel: [UsageRow]
    public var totals: UsageTotals
    public var from: Date
    public var to: Date
    public var granularity: Granularity
    /// The live window card for this source, if any.
    public var window: UsageWindow?
    /// Non-nil when the refresh failed; series/totals are then empty.
    public var error: String?
    /// Server-side resource limits (KIX only) for every user owning a
    /// selected key, including the bearer user's own. Independent of the
    /// date range.
    public var rlimits: [ResourceLimit]

    public init(
        kind: SourceKind,
        series: [UsageRow] = [],
        byModel: [UsageRow] = [],
        totals: UsageTotals = .zero,
        from: Date,
        to: Date,
        granularity: Granularity,
        window: UsageWindow? = nil,
        error: String? = nil,
        rlimits: [ResourceLimit] = []
    ) {
        self.rlimits = rlimits
        self.kind = kind
        self.series = series
        self.byModel = byModel
        self.totals = totals
        self.from = from
        self.to = to
        self.granularity = granularity
        self.window = window
        self.error = error
    }

    /// An empty failed snapshot carrying an error message.
    public static func failed(
        _ kind: SourceKind,
        range: DateRange,
        granularity: Granularity,
        error: String
    ) -> SourceSnapshot {
        SourceSnapshot(
            kind: kind, from: range.from, to: range.to,
            granularity: granularity, error: error)
    }
}

/// A half-open-ish date range; `to` is inclusive of its day in practice.
public struct DateRange: Sendable, Equatable {
    public var from: Date
    public var to: Date

    public init(from: Date, to: Date) {
        self.from = from
        self.to = to
    }
}
