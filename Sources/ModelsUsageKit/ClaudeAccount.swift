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

    /// Pro/Max/Team bill against a fixed rolling 5-hour session quota, so the
    /// "% of quota" gauge is meaningful. Enterprise is usage-based — there is
    /// no fixed token cap — so we show consumption + estimated spend instead.
    public var usesFixedSessionQuota: Bool {
        switch self {
        case .pro, .max, .team:        return true
        case .enterprise, .free, .unknown: return false
        }
    }
}

/// The locally-readable facts about the signed-in Claude account, parsed from
/// `~/.claude.json`. Carries no secrets — just plan/org/tier metadata used to
/// adapt the Claude usage card. Defaults to `.unknown` when the file is
/// absent or unparseable, so callers never have to special-case missing data.
public struct ClaudeAccount: Sendable, Equatable {
    public var plan: ClaudePlan
    public var organizationName: String?
    public var seatTier: String?
    /// True when the seat is billed by usage rather than a flat subscription.
    public var usageBased: Bool
    /// Whether the account can spend beyond its base allotment ("extra usage").
    public var hasExtraUsage: Bool

    public init(
        plan: ClaudePlan = .unknown,
        organizationName: String? = nil,
        seatTier: String? = nil,
        usageBased: Bool = false,
        hasExtraUsage: Bool = false
    ) {
        self.plan = plan
        self.organizationName = organizationName
        self.seatTier = seatTier
        self.usageBased = usageBased
        self.hasExtraUsage = hasExtraUsage
    }

    public static let unknown = ClaudeAccount()

    /// Short label for the card badge, e.g. "Enterprise · University of Bergen"
    /// or just "Max". Nil for an unknown/empty account so no badge is drawn.
    public var badgeText: String? {
        guard plan != .unknown else { return nil }
        if let org = organizationName, !org.isEmpty {
            return "\(plan.displayName) · \(org)"
        }
        return plan.displayName
    }

    // MARK: - Parsing

    private struct Wire: Decodable {
        var oauthAccount: OAuth?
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
        return ClaudeAccount(
            plan: planFrom(organizationType: type, seatTier: tier),
            organizationName: oauth.organizationName,
            seatTier: oauth.seatTier,
            usageBased: tier.contains("usage_based"),
            hasExtraUsage: oauth.hasExtraUsageEnabled ?? false)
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
}
