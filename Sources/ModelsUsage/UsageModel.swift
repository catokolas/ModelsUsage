import SwiftUI
import Combine
import ModelsUsageKit

/// The single observable model that drives the whole app. Owns settings,
/// the three sources, periodic refresh, and the 1-second clock that
/// powers the live-card countdowns. Mirrors the role `SpoonCatalogModel`
/// plays in MacSpoonsTweaks.
@MainActor
final class UsageModel: ObservableObject {

    enum LoadState: Equatable { case idle, loading, loaded }

    /// A dashboard tab: the cross-source Summary, or one source's detail.
    enum Tab: Hashable {
        case summary
        case source(SourceKind)

        /// Stable string used to persist the selection in settings.json.
        var persistedID: String {
            switch self {
            case .summary:         return "summary"
            case .source(let k):   return k.rawValue
            }
        }

        init(persistedID: String) {
            if let kind = SourceKind(rawValue: persistedID) {
                self = .source(kind)
            } else {
                self = .summary
            }
        }
    }

    // MARK: - Published state

    @Published var settings: ModelsUsageKit.Settings
    /// Working copy of the KIX token for the Settings UI; persisted to the
    /// Keychain on save (never written to the settings JSON). Loaded
    /// lazily — see `loadKixTokenIfNeeded()` — so we don't trigger a
    /// Keychain-access prompt unless the user opens Settings.
    @Published var kixToken: String = ""
    @Published private(set) var snapshots: [SourceKind: SourceSnapshot] = [:]
    @Published private(set) var windows: [SourceKind: UsageWindow] = [:]
    /// The detected Claude account (plan/org/tier), shown on the Claude tab.
    @Published private(set) var claudeAccount: ClaudeAccount = .unknown
    @Published private(set) var summary: [SummaryRow] = []
    @Published private(set) var loadState: LoadState = .idle
    /// Last known USD→NOK rate, used by `formatter` for cost rendering.
    @Published private(set) var usdToNok = ExchangeRateStore.fallbackUSDToNOK
    @Published private(set) var lastRefresh: Date?
    @Published var selectedTab: Tab = .summary {
        didSet {
            persistSelectedTab()
            // Leaving a tab closes its inline settings editor.
            if oldValue != selectedTab { showingSettings = false }
        }
    }
    /// When true, the current tab's pane shows its inline settings editor
    /// instead of its data (no separate Settings window).
    @Published var showingSettings = false

    // MARK: - Dependencies

    private let settingsStore = SettingsStore()
    private let keychain = KeychainStore()
    private let httpClient: any HTTPClient = URLSessionHTTPClient()
    private let claudeCache = FileAggCache(name: "claude")
    private let codexCache = FileAggCache(name: "codex")
    /// USD→NOK rate for cost rendering in the Norwegian number format.
    /// Fetched at most once a day; see `ExchangeRateStore`.
    private lazy var exchangeRates = ExchangeRateStore(client: httpClient)

    private var refreshTimer: Timer?
    private var started = false
    /// Whether `kixToken` has been read from the Keychain yet. Until it
    /// has, we never write the token back (so saving unrelated settings
    /// can't clobber the stored value with an empty string).
    private var kixTokenLoaded = false
    /// In-memory cache of the Keychain token, read at most once per run.
    /// Reading the Keychain can show a synchronous, blocking system prompt
    /// (especially under ad-hoc signing), so we read it off the main
    /// thread and never re-read on a hot path like `refresh()`.
    private var tokenCached = false
    private var cachedToken: String?
    /// The single in-flight Keychain read, shared by concurrent callers so
    /// the system prompt is never spawned twice at once.
    private var tokenTask: Task<String?, Never>?
    /// In-memory cache of KIX's year-to-date day series, so changing the
    /// range/granularity/tab re-derives locally instead of re-hitting the
    /// rate-limited KIX API (max ~10 requests / 60s).
    /// The resource limits from the same response are cached alongside;
    /// they are current as of `at`. `config` and `token` record what the
    /// data was fetched with, so a settings change invalidates it.
    private var kixCache: (
        series: [UsageRow], rlimits: [ResourceLimit],
        config: KixSettings, token: String?, at: Date)?
    /// Minimum spacing between actual KIX fetches, even when forced.
    private let kixMinFetchInterval: TimeInterval = 6

    // MARK: - Init

    init() {
        let store = SettingsStore()
        let loaded = store.load()
        self.settings = loaded
        // Restore the last-viewed tab, but fall back to Summary if it
        // points at a source that's no longer active. (Assigning in init
        // does not fire the didSet observer.)
        let restored = Tab(persistedID: loaded.lastSelectedTab)
        if case .source(let kind) = restored, !loaded.isActive(kind) {
            self.selectedTab = .summary
        } else {
            self.selectedTab = restored
        }
        // Note: the Keychain token is NOT read here — that would prompt
        // for Keychain access on every launch. It's loaded on demand.
    }

    /// Show the inline settings editor for the current tab.
    func openSettings() { showingSettings = true }

    /// Change the auto-refresh interval (top-right control). Restarts the
    /// timer; no data refetch needed.
    func setRefreshSeconds(_ seconds: Int) {
        settings.refreshSeconds = seconds
        saveSettings()
        restartRefreshTimer()
    }

    /// Change the compact number format (menu-bar submenu). Persists and
    /// re-renders; no refetch needed.
    func setNumberFormat(_ format: NumberFormat) {
        settings.numberFormat = format
        saveSettings()
        // Switching to the Norwegian format means costs are now shown in
        // kroner — make sure we have a rate for them.
        Task { await refreshExchangeRateIfNeeded() }
    }

    /// Costs render in kroner only in the Norwegian number format, so the
    /// rate is fetched only then — and the store itself hits the network
    /// at most once a day.
    private func refreshExchangeRateIfNeeded() async {
        guard CompactNumberFormatter(settings.numberFormat).style == .no
        else { return }
        let rate = await exchangeRates.usdToNok()
        if rate != usdToNok { usdToNok = rate }
    }

    /// Options offered by the refresh-interval control.
    static let refreshOptions: [(label: String, seconds: Int)] = [
        ("1 min", 60), ("5 min", 300), ("15 min", 900), ("30 min", 1800),
    ]

    var refreshIntervalLabel: String {
        Self.refreshOptions.first { $0.seconds == settings.refreshSeconds }?.label
            ?? "\(settings.refreshSeconds)s"
    }

    /// Persist just the selected tab (no refresh needed).
    private func persistSelectedTab() {
        settings.lastSelectedTab = selectedTab.persistedID
        try? settingsStore.save(settings)
    }

    /// The KIX token, read from the Keychain at most once (off the main
    /// thread) and cached thereafter. Concurrent callers share a single
    /// in-flight read so the Keychain prompt can never appear twice.
    private func currentToken() async -> String? {
        if tokenCached { return cachedToken }
        // Reuse the in-flight read if one is already running. The check +
        // assignment below run synchronously on the main actor before the
        // first `await`, so a second caller always sees `tokenTask` set.
        if let task = tokenTask { return await task.value }
        let keychain = self.keychain
        let task = Task.detached { keychain.read() }
        tokenTask = task
        let token = await task.value
        cachedToken = token
        tokenCached = true
        tokenTask = nil
        return token
    }

    /// Populate the Settings field from the Keychain the first time the
    /// Settings screen needs it. Done off the main thread so a blocking
    /// Keychain prompt never beachballs the UI.
    func loadKixTokenIfNeeded() {
        guard !kixTokenLoaded else { return }
        kixTokenLoaded = true
        Task {
            self.kixToken = await currentToken() ?? ""
        }
    }

    // MARK: - Lifecycle

    /// Called once from the window's `.task`. Idempotent.
    func start() async {
        guard !started else { return }
        started = true
        restartRefreshTimer()
        await refresh(forced: true)
    }

    private func restartRefreshTimer() {
        refreshTimer?.invalidate()
        let interval = TimeInterval(max(30, settings.refreshSeconds))
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh(forced: true) }
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    /// Refresh the dashboard from the network/manual button. Forced.
    func refreshNow() async { await refresh(forced: true) }

    // MARK: - Derived

    var activeTabs: [Tab] {
        var tabs: [Tab] = [.summary]
        for kind in SourceKind.allCases where settings.isActive(kind) {
            tabs.append(.source(kind))
        }
        return tabs
    }

    var formatter: CompactNumberFormatter {
        CompactNumberFormatter(settings.numberFormat, usdToNok: usdToNok)
    }

    func isActive(_ kind: SourceKind) -> Bool { settings.isActive(kind) }

    // MARK: - Font size

    var fontSize: FontSizePreset { settings.fontSize }

    var canIncreaseFontSize: Bool { FontSizePreset.allCases.last != fontSize }
    var canDecreaseFontSize: Bool { FontSizePreset.allCases.first != fontSize }

    func increaseFontSize() {
        let all = FontSizePreset.allCases
        guard let i = all.firstIndex(of: fontSize), i + 1 < all.count else { return }
        applyFontSize(all[i + 1])
    }

    func decreaseFontSize() {
        let all = FontSizePreset.allCases
        guard let i = all.firstIndex(of: fontSize), i > 0 else { return }
        applyFontSize(all[i - 1])
    }

    private func applyFontSize(_ next: FontSizePreset) {
        settings.fontSize = next
        saveSettings()
    }

    // MARK: - Mutations

    /// Toggle a source on/off, persist, fix up the selected tab, refresh.
    func setActive(_ kind: SourceKind, _ active: Bool) {
        var set = settings.activeSources.filter { $0 != kind }
        if active { set.append(kind) }
        // Keep canonical order.
        settings.activeSources = SourceKind.allCases.filter { set.contains($0) }
        if case .source(let selected) = selectedTab, !settings.isActive(selected) {
            selectedTab = .summary
        }
        persistAndRefresh()
    }

    /// Persist settings (+ token) and re-derive the dashboard. NOT forced:
    /// range/granularity/toggle changes reuse the cached KIX data instead
    /// of hitting the rate-limited API.
    func persistAndRefresh() {
        saveSettings()
        restartRefreshTimer()
        Task { await refresh(forced: false) }
    }

    func saveSettings() {
        try? settingsStore.save(settings)
        // Only persist the token if it's actually been loaded/edited, so
        // saving unrelated settings doesn't overwrite the stored secret.
        if kixTokenLoaded {
            keychain.save(kixToken)
            // Keep the in-memory cache in sync so refresh() uses the new
            // value without going back to the Keychain.
            cachedToken = kixToken.isEmpty ? nil : kixToken
            tokenCached = true
        }
    }

    // MARK: - Refresh

    /// Sendable bundle returned from the off-main refresh work.
    private struct RefreshResult: Sendable {
        var snapshots: [SourceKind: SourceSnapshot]
        var windows: [SourceKind: UsageWindow]
        var claudeAccount: ClaudeAccount
        var summary: [SummaryRow]
        var at: Date
    }

    /// - Parameter forced: when true, fetch fresh KIX data (subject to the
    ///   6s min-interval throttle). When false, reuse the cached KIX day
    ///   series so range/granularity/tab changes cost no network calls.
    func refresh(forced: Bool) async {
        loadState = .loading
        let settings = self.settings

        await refreshExchangeRateIfNeeded()

        // Resolve KIX's year-to-date day series, fetching at most one
        // request and only when needed.
        let kix = settings.isActive(.kix)
            ? await resolveKixYearSeries(forced: forced, settings: settings)
            : (series: [UsageRow](), rlimits: [ResourceLimit](), error: nil as String?)

        let claudeCache = self.claudeCache
        let codexCache = self.codexCache

        let result = await Task.detached(priority: .userInitiated) {
            await Self.computeRefresh(
                settings: settings,
                kixSeries: kix.series, kixRlimits: kix.rlimits, kixError: kix.error,
                claudeCache: claudeCache, codexCache: codexCache)
        }.value

        self.snapshots = result.snapshots
        self.windows = result.windows
        self.claudeAccount = result.claudeAccount
        self.summary = result.summary
        self.lastRefresh = result.at
        self.loadState = .loaded
    }

    /// Return KIX's year day series, hitting the network only when forced
    /// and the throttle allows it. On error, fall back to the last good
    /// cached series (showing stale data beats erroring on a rate-limit).
    private func resolveKixYearSeries(
        forced: Bool, settings: ModelsUsageKit.Settings
    ) async -> (series: [UsageRow], rlimits: [ResourceLimit], error: String?) {
        let now = Date()
        // Already in memory whenever a cache exists (it was needed to fill
        // it), so this never adds a Keychain prompt on the reuse path.
        let token = await currentToken()
        // Cached data belongs to one server/key filter/token. After any of
        // them changes, drop it — so we fetch now instead of showing the
        // old server's data, and never fall back to it on error.
        if let cache = kixCache, cache.config != settings.kix || cache.token != token {
            kixCache = nil
        }
        if let cache = kixCache {
            let age = now.timeIntervalSince(cache.at)
            // Reuse cache for any non-forced call, or when a forced call
            // arrives within the min-interval throttle window.
            if !forced || age < kixMinFetchInterval {
                return (cache.series, cache.rlimits, nil)
            }
        }

        let httpClient = self.httpClient
        let yearRange = DateRange(
            from: DateMath.startOfYear(now), to: DateMath.endOfDay(now))
        let snap = await Task.detached(priority: .userInitiated) {
            let kix = KixSource(
                client: httpClient, config: { settings.kix }, token: { token })
            return await kix.snapshot(range: yearRange, granularity: .day)
        }.value

        if let error = snap.error {
            // Keep showing the last good data if we have it.
            if let cache = kixCache { return (cache.series, cache.rlimits, nil) }
            return ([], [], error)
        }
        kixCache = (snap.series, snap.rlimits, settings.kix, token, now)
        return (snap.series, snap.rlimits, nil)
    }

    private static func computeRefresh(
        settings: ModelsUsageKit.Settings,
        kixSeries: [UsageRow],
        kixRlimits: [ResourceLimit],
        kixError: String?,
        claudeCache: FileAggCache,
        codexCache: FileAggCache
    ) async -> RefreshResult {
        let now = Date()
        let range = settings.dateRange(now: now)
        let yearRange = DateRange(
            from: DateMath.startOfYear(now), to: DateMath.endOfDay(now))
        let active = settings.activeSet
        let gran = settings.granularity

        let claude = ClaudeSource(cache: claudeCache)
        let codex = CodexSource(cache: codexCache)

        var snaps: [SourceKind: SourceSnapshot] = [:]
        var windows: [SourceKind: UsageWindow] = [:]
        var daySeries: [SourceKind: [UsageRow]] = [:]
        // Detected Claude plan/org — only needed when Claude is active.
        var claudeAccount = ClaudeAccount.unknown

        // Each source produces a year-to-date day series once; the tab
        // view for the current range/granularity is derived locally.
        if active.contains(.kix) {
            daySeries[.kix] = kixSeries
            let window = kixTodayWindow(
                from: kixSeries, limits: kixRlimits.filter(\.isOwn), now: now)
            windows[.kix] = window
            snaps[.kix] = UsageAggregation.snapshot(
                kind: .kix, daySeries: kixSeries, range: range,
                granularity: gran, window: window, error: kixError,
                rlimits: kixRlimits)
        }
        if active.contains(.claude) {
            claudeAccount = ClaudeAccount.load()
            let year = await claude.snapshot(range: yearRange, granularity: .day).series
            daySeries[.claude] = year
            let window = claude.sessionWindow(
                now: now, quotaTokens: settings.claudeQuotaTokens,
                account: claudeAccount)
            windows[.claude] = window
            snaps[.claude] = UsageAggregation.snapshot(
                kind: .claude, daySeries: year, range: range,
                granularity: gran, window: window)
        }
        if active.contains(.codex) {
            let year = await codex.snapshot(range: yearRange, granularity: .day).series
            daySeries[.codex] = year
            let window = codex.usageWindow(
                now: now, quotaTokens: settings.codexQuotaTokens)
            windows[.codex] = window
            snaps[.codex] = UsageAggregation.snapshot(
                kind: .codex, daySeries: year, range: range,
                granularity: gran, window: window)
        }

        let summary = SummaryBuilder.build(daySeriesBySource: daySeries, now: now)
        return RefreshResult(
            snapshots: snaps, windows: windows, claudeAccount: claudeAccount,
            summary: summary, at: now)
    }

    /// KIX "today so far" card derived from the year day-series (no extra
    /// HTTP call): billed tokens whose bucket is today, plus the user's
    /// own resource limits from the same response.
    private static func kixTodayWindow(
        from daySeries: [UsageRow], limits: [ResourceLimit], now: Date
    ) -> UsageWindow {
        let today = DateMath.isoDay(now)
        let rows = daySeries.filter { $0.date == today }
        let billed = rows.reduce(0) { $0 + $1.billedTokens }
        let cost = rows.reduce(0.0) { $0 + $1.costUSD }
        let top = rows.max { $0.billedTokens < $1.billedTokens }?.model
        return UsageWindow(
            tokensUsed: billed,
            quotaTokens: nil,
            resetEpoch: DateMath.endOfDay(now),
            lastModel: top,
            costUSD: cost > 0 ? cost : nil,
            limits: limits,
            label: "Today")
    }
}
