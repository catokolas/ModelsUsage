import Foundation

/// The Claude subscription/plan a logged-in account is on. Inferred from
/// `~/.claude.json`'s `oauthAccount` block — the only local record of it.
public enum ClaudePlan: String, Codable, Sendable, Equatable {
    case free
    case pro
    case max
    case team
    case enterprise
    case unknown

    public var displayName: String {
        switch self {
        case .free:       return "Free"
        case .pro:        return "Pro"
        case .max:        return "Max"
        case .team:       return "Team"
        case .enterprise: return "Enterprise"
        case .unknown:    return "Unknown"
        }
    }
}

/// How a seat pays for usage, which decides what the Claude card can show.
///
/// - `seatBased`: a flat subscription with a per-seat allowance that resets
///   on a rolling 5-hour window (and weekly). Pro, Max, Team, and
///   seat-based Enterprise (Standard/Premium/Education seats). The quota
///   gauge applies.
/// - `usageBased`: Enterprise seats billed at API rates with no plan or
///   seat-level limits. A quota gauge would be meaningless; the card
///   shows usage and estimated spend instead.
/// - `unknown`: no account info; treated like `seatBased` so the
///   configured quota still applies.
public enum ClaudeBilling: String, Codable, Sendable, Equatable {
    case seatBased
    case usageBased
    case unknown
}

/// The locally-readable facts about the signed-in Claude account, parsed from
/// `~/.claude.json`. Carries no secrets — just plan/org/tier metadata used to
/// adapt the Claude usage card. Defaults to `.unknown` when the file is
/// absent or unparseable, so callers never have to special-case missing data.
public struct ClaudeAccount: Sendable, Equatable {
    public var plan: ClaudePlan
    public var organizationName: String?
    /// Raw `seatTier`, e.g. "enterprise_higher_ed" or "max_20x".
    public var seatTier: String?
    public var billing: ClaudeBilling
    /// Whether the account can spend beyond its base allotment ("extra usage").
    public var hasExtraUsage: Bool
    /// True when the organization has turned extra usage off, so hitting
    /// the session/weekly limit means waiting for the reset.
    public var extraUsageDisabledByOrg: Bool

    public init(
        plan: ClaudePlan = .unknown,
        organizationName: String? = nil,
        seatTier: String? = nil,
        billing: ClaudeBilling = .unknown,
        hasExtraUsage: Bool = false,
        extraUsageDisabledByOrg: Bool = false
    ) {
        self.plan = plan
        self.organizationName = organizationName
        self.seatTier = seatTier
        self.billing = billing
        self.hasExtraUsage = hasExtraUsage
        self.extraUsageDisabledByOrg = extraUsageDisabledByOrg
    }

    public static let unknown = ClaudeAccount()

    /// True when the seat is billed by usage rather than a flat subscription.
    public var usageBased: Bool { billing == .usageBased }

    /// Whether usage counts against a rolling 5-hour session allowance, so
    /// the configured quota gauge is meaningful. Only usage-based seats
    /// have no such limit; unknown accounts keep the gauge.
    public var hasSessionLimits: Bool { billing != .usageBased }

    /// Human-readable seat type, e.g. "Education" for
    /// "enterprise_higher_ed". Nil when the tier adds nothing beyond the
    /// plan name (e.g. "pro", "max_20x") or is unrecognized.
    public var seatDisplayName: String? {
        guard let tier = seatTier?.lowercased(), !tier.isEmpty else { return nil }
        if tier.contains("usage_based") { return "Usage-based" }
        if tier.contains("higher_ed") || tier.contains("edu") { return "Education" }
        if tier.contains("premium") { return "Premium" }
        if tier.contains("standard") { return "Standard" }
        return nil
    }

    /// Short label for the card badge, e.g. "Enterprise (Education) ·
    /// University of Bergen" or just "Max". Nil for an unknown/empty
    /// account so no badge is drawn. The usage-based seat type is left
    /// out, as the card's own label already says "Usage-based".
    public var badgeText: String? {
        guard plan != .unknown else { return nil }
        var text = plan.displayName
        if let seat = seatDisplayName, !usageBased {
            text += " (\(seat))"
        }
        if let org = organizationName, !org.isEmpty {
            text += " · \(org)"
        }
        return text
    }

    // MARK: - Parsing

    private struct Wire: Decodable {
        var oauthAccount: OAuth?
        /// Top-level; e.g. "org_level_disabled" when the organization has
        /// turned extra usage off.
        var cachedExtraUsageDisabledReason: String?
        struct OAuth: Decodable {
            var organizationType: String?
            var seatTier: String?
            var organizationName: String?
            var hasExtraUsageEnabled: Bool?
        }
    }

    /// Parse raw `~/.claude.json` bytes. Returns `.unknown` if the JSON is
    /// missing the `oauthAccount` block or can't be decoded at all.
    public static func parse(_ data: Data) -> ClaudeAccount {
        guard let wire = try? JSONDecoder().decode(Wire.self, from: data),
              let oauth = wire.oauthAccount
        else { return .unknown }

        let type = oauth.organizationType?.lowercased() ?? ""
        let tier = oauth.seatTier?.lowercased() ?? ""
        let plan = planFrom(organizationType: type, seatTier: tier)
        let extraUsage = oauth.hasExtraUsageEnabled ?? false
        return ClaudeAccount(
            plan: plan,
            organizationName: oauth.organizationName,
            seatTier: oauth.seatTier,
            billing: billingFrom(plan: plan, seatTier: tier),
            hasExtraUsage: extraUsage,
            extraUsageDisabledByOrg: !extraUsage
                && (wire.cachedExtraUsageDisabledReason?.lowercased()
                    .contains("org") ?? false))
    }

    /// Load and parse `~/.claude.json` (overridable for tests). Any failure
    /// — missing file, unreadable, malformed — yields `.unknown`.
    public static func load(url: URL = defaultURL) -> ClaudeAccount {
        guard let data = try? Data(contentsOf: url) else { return .unknown }
        return parse(data)
    }

    public static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude.json", isDirectory: false)
    }

    /// Map `organizationType` (preferred) then `seatTier` substrings onto a
    /// plan. Enterprise wins outright; otherwise the most specific match.
    private static func planFrom(organizationType: String, seatTier: String) -> ClaudePlan {
        let haystack = organizationType + " " + seatTier
        if haystack.contains("enterprise") { return .enterprise }
        if haystack.contains("team")       { return .team }
        if haystack.contains("max")        { return .max }
        if haystack.contains("pro")        { return .pro }
        if haystack.contains("free")       { return .free }
        return .unknown
    }

    /// Only an explicit "usage_based" seat tier means no session limits.
    /// Every other known plan — including Enterprise Standard, Premium and
    /// Education seats — is seat-based with 5-hour and weekly allowances.
    private static func billingFrom(plan: ClaudePlan, seatTier: String) -> ClaudeBilling {
        if seatTier.contains("usage_based") { return .usageBased }
        return plan == .unknown ? .unknown : .seatBased
    }
}
