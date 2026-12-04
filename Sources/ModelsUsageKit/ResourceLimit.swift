import Foundation

/// One configured KIX resource limit (rlimit) and the usage counted
/// against it in the current window, as reported in the `rlimits` array
/// of the KIX `/api/usage` response.
///
/// Limits apply per KIX user account, across all of that user's keys —
/// not just the keys selected in Settings — and independently of the
/// requested date range.
///
/// `exceeded` is computed by the server from usage at request time. The
/// server enforces limits in a separate periodic job, so `exceeded` does
/// not guarantee that requests are being rejected right now.
public struct ResourceLimit: Codable, Equatable, Sendable, Identifiable {
    /// The KIX user the limit belongs to, when that is not the user who
    /// owns the bearer token (only admins can see other users' limits).
    /// Nil for the bearer user's own limits.
    public var ownerUsername: String?
    /// The configured period, e.g. "1 day", "2 weeks", "1 month".
    public var period: String
    /// Start of the current window (inclusive).
    public var windowStart: Date
    /// End of the current window (exclusive); the limit resets here.
    public var windowEnd: Date
    /// USD spent in the window; nil when the limit has no cost dimension.
    public var costUsedUSD: Double?
    public var costLimitUSD: Double?
    /// Requests made in the window; nil when the limit has no request
    /// dimension.
    public var requestsUsed: Int?
    public var requestsLimit: Int?
    /// True when any configured dimension is at or above its limit.
    public var exceeded: Bool

    public init(
        ownerUsername: String? = nil,
        period: String,
        windowStart: Date,
        windowEnd: Date,
        costUsedUSD: Double? = nil,
        costLimitUSD: Double? = nil,
        requestsUsed: Int? = nil,
        requestsLimit: Int? = nil,
        exceeded: Bool = false
    ) {
        self.ownerUsername = ownerUsername
        self.period = period
        self.windowStart = windowStart
        self.windowEnd = windowEnd
        self.costUsedUSD = costUsedUSD
        self.costLimitUSD = costLimitUSD
        self.requestsUsed = requestsUsed
        self.requestsLimit = requestsLimit
        self.exceeded = exceeded
    }

    public var id: String { (ownerUsername ?? "") + "\u{0}" + period }

    /// Whether this limit belongs to the bearer token's own user.
    public var isOwn: Bool { ownerUsername == nil }

    /// Fraction of the cost limit used (0...1), or nil without one.
    public var costFraction: Double? {
        Self.fraction(costUsedUSD, costLimitUSD)
    }

    /// Fraction of the request limit used (0...1), or nil without one.
    public var requestsFraction: Double? {
        Self.fraction(requestsUsed.map(Double.init), requestsLimit.map(Double.init))
    }

    /// The fraction of the tighter dimension, clamped to 0...1. An
    /// exceeded limit always reads as full, even with a zero limit.
    public var fractionUsed: Double {
        if exceeded { return 1 }
        return max(costFraction ?? 0, requestsFraction ?? 0)
    }

    /// The limit closest to (or furthest past) its cap, used for compact
    /// read-outs such as the menu bar.
    public static func tightest(_ limits: [ResourceLimit]) -> ResourceLimit? {
        limits.max { $0.fractionUsed < $1.fractionUsed }
    }

    private static func fraction(_ used: Double?, _ limit: Double?) -> Double? {
        guard let used, let limit else { return nil }
        guard limit > 0 else { return used > 0 ? 1 : 0 }
        return min(1, max(0, used / limit))
    }
}
