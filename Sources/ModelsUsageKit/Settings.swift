import Foundation

/// User-selectable UI font-size step. The numeric scale + Dynamic Type
/// mapping live in the app target (SwiftUI), keeping this Kit enum pure.
public enum FontSizePreset: String, Codable, CaseIterable, Equatable, Sendable {
    case standard
    case large
    case xLarge
    case xxLarge

    public var label: String {
        switch self {
        case .standard: return "Standard"
        case .large:    return "Large"
        case .xLarge:   return "Larger"
        case .xxLarge:  return "Largest"
        }
    }
}

/// A preset date range for the dashboard.
public enum RangePreset: String, Codable, CaseIterable, Sendable {
    case today
    case thisWeek
    case thisMonth
    case thisYear
    case custom

    public var label: String {
        switch self {
        case .today:     return "Today"
        case .thisWeek:  return "This Week"
        case .thisMonth: return "This Month"
        case .thisYear:  return "This Year"
        case .custom:    return "Custom"
        }
    }
}

/// KIX-specific connection settings (the bearer token is NOT here — it
/// lives in the Keychain via `KeychainStore`).
public struct KixSettings: Codable, Equatable, Sendable {
    public var baseURL: String
    public var usagePath: String
    /// Optional API-key UUID filter; empty means "all keys".
    public var keys: [String]

    public init(
        baseURL: String = "http://127.0.0.1:8000",
        usagePath: String = "/api/usage",
        keys: [String] = []
    ) {
        self.baseURL = baseURL
        self.usagePath = usagePath
        self.keys = keys
    }
}

/// Everything the app persists to disk (minus secrets).
public struct Settings: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    /// Which sources are enabled — drives which tabs/summary rows show.
    public var activeSources: [SourceKind]
    public var granularity: Granularity
    public var preset: RangePreset
    /// Used only when `preset == .custom`; "YYYY-MM-DD" UTC day strings.
    public var customFrom: String?
    public var customTo: String?
    public var refreshSeconds: Int
    public var numberFormat: NumberFormat
    public var fontSize: FontSizePreset
    /// Last-viewed dashboard tab: "summary" or a `SourceKind` raw value.
    public var lastSelectedTab: String
    public var kix: KixSettings
    /// Cost- and model-weighted token cap for Claude's 5h window, in
    /// Opus-equivalent tokens (Sonnet/Haiku count proportionally less; see
    /// `ClaudeSource.modelWeight`). 0 = no quota. Calibrate against a real
    /// claude.com reading — it's an estimate from local logs, not the
    /// authoritative subscription figure.
    public var claudeQuotaTokens: Int
    /// Token cap for Codex's current window (0 = no quota).
    public var codexQuotaTokens: Int

    public init(
        schemaVersion: Int = 1,
        // KIX is off by default — it needs a server URL + token before it
        // can do anything, so users opt in via the Active sources menu.
        activeSources: [SourceKind] = [.claude, .codex],
        granularity: Granularity = .month,
        preset: RangePreset = .thisMonth,
        customFrom: String? = nil,
        customTo: String? = nil,
        refreshSeconds: Int = 300,
        numberFormat: NumberFormat = .auto,
        fontSize: FontSizePreset = .large,
        lastSelectedTab: String = "summary",
        kix: KixSettings = KixSettings(),
        claudeQuotaTokens: Int = 10_000_000,
        codexQuotaTokens: Int = 0
    ) {
        self.schemaVersion = schemaVersion
        self.activeSources = activeSources
        self.granularity = granularity
        self.preset = preset
        self.customFrom = customFrom
        self.customTo = customTo
        self.refreshSeconds = refreshSeconds
        self.numberFormat = numberFormat
        self.fontSize = fontSize
        self.lastSelectedTab = lastSelectedTab
        self.kix = kix
        self.claudeQuotaTokens = claudeQuotaTokens
        self.codexQuotaTokens = codexQuotaTokens
    }

    /// Lenient decoder: every field falls back to its default when absent,
    /// so adding a field doesn't invalidate a user's existing settings.json.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Settings()
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? d.schemaVersion
        activeSources = try c.decodeIfPresent([SourceKind].self, forKey: .activeSources) ?? d.activeSources
        granularity = try c.decodeIfPresent(Granularity.self, forKey: .granularity) ?? d.granularity
        preset = try c.decodeIfPresent(RangePreset.self, forKey: .preset) ?? d.preset
        customFrom = try c.decodeIfPresent(String.self, forKey: .customFrom)
        customTo = try c.decodeIfPresent(String.self, forKey: .customTo)
        refreshSeconds = try c.decodeIfPresent(Int.self, forKey: .refreshSeconds) ?? d.refreshSeconds
        numberFormat = try c.decodeIfPresent(NumberFormat.self, forKey: .numberFormat) ?? d.numberFormat
        fontSize = try c.decodeIfPresent(FontSizePreset.self, forKey: .fontSize) ?? d.fontSize
        lastSelectedTab = try c.decodeIfPresent(String.self, forKey: .lastSelectedTab) ?? d.lastSelectedTab
        kix = try c.decodeIfPresent(KixSettings.self, forKey: .kix) ?? d.kix
        claudeQuotaTokens = try c.decodeIfPresent(Int.self, forKey: .claudeQuotaTokens) ?? d.claudeQuotaTokens
        codexQuotaTokens = try c.decodeIfPresent(Int.self, forKey: .codexQuotaTokens) ?? d.codexQuotaTokens
    }

    /// Active sources as a set, in canonical `SourceKind.allCases` order
    /// (deduplicated).
    public var activeSet: Set<SourceKind> { Set(activeSources) }

    public func isActive(_ kind: SourceKind) -> Bool {
        activeSources.contains(kind)
    }

    /// Resolve the configured preset/custom range against `now` (UTC).
    public func dateRange(now: Date = Date()) -> DateRange {
        let endOfToday = DateMath.endOfDay(now)
        switch preset {
        case .today:
            return DateRange(from: DateMath.startOfDay(now), to: endOfToday)
        case .thisWeek:
            return DateRange(from: DateMath.startOfWeek(now), to: endOfToday)
        case .thisMonth:
            return DateRange(from: DateMath.startOfMonth(now), to: endOfToday)
        case .thisYear:
            return DateRange(from: DateMath.startOfYear(now), to: endOfToday)
        case .custom:
            let from = customFrom.flatMap {
                DateMath.parseTimestamp($0 + "T00:00:00Z")
            } ?? DateMath.startOfMonth(now)
            let to = customTo.flatMap {
                DateMath.parseTimestamp($0 + "T23:59:59Z")
            } ?? endOfToday
            return DateRange(from: from, to: to)
        }
    }
}

/// JSON persistence for `Settings` under Application Support.
public struct SettingsStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL? = nil) {
        if let explicit = fileURL {
            self.fileURL = explicit
            return
        }
        let base = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first ?? URL(fileURLWithPath: NSTemporaryDirectory())
        self.fileURL = base
            .appendingPathComponent("ModelsUsage", isDirectory: true)
            .appendingPathComponent("settings.json")
    }

    /// Load settings, or defaults if the file is missing/unreadable.
    public func load() -> Settings {
        guard let data = try? Data(contentsOf: fileURL),
              let settings = try? JSONDecoder().decode(Settings.self, from: data)
        else { return Settings() }
        return settings
    }

    public func save(_ settings: Settings) throws {
        let dir = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(settings)
        try data.write(to: fileURL, options: .atomic)
    }
}
