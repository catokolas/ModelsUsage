import Foundation
import Testing
@testable import ModelsUsageKit

@Suite("SettingsStore")
struct SettingsStoreTests {

    private func tempURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("settings.json")
    }

    @Test
    func roundTrips() throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = SettingsStore(fileURL: url)

        var settings = Settings()
        settings.granularity = .day
        settings.activeSources = [.claude, .codex]
        settings.kix.baseURL = "http://host:9000"
        settings.codexQuotaTokens = 1234

        try store.save(settings)
        let loaded = store.load()
        #expect(loaded == settings)
    }

    @Test
    func missingFileGivesDefaults() {
        let store = SettingsStore(fileURL: tempURL())
        let loaded = store.load()
        #expect(loaded == Settings())
        // KIX is off by default — it needs configuration before use.
        #expect(loaded.activeSet == Set([.claude, .codex]))
    }

    @Test
    func dateRangePresets() {
        let now = DateMath.parseTimestamp("2026-06-20T12:00:00Z")!
        var s = Settings()
        s.preset = .today
        let today = s.dateRange(now: now)
        #expect(DateMath.isoDay(today.from) == "2026-06-20")

        s.preset = .thisYear
        #expect(DateMath.isoDay(s.dateRange(now: now).from) == "2026-01-01")
    }
}
