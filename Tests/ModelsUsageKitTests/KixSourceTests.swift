import Foundation
import Testing
@testable import ModelsUsageKit

@Suite("KixSource")
struct KixSourceTests {

    private func fixtureData() throws -> Data {
        let url = try #require(Bundle.module.url(
            forResource: "kix-response", withExtension: "json",
            subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    private func range() -> DateRange {
        DateRange(
            from: DateMath.parseTimestamp("2026-06-01T00:00:00Z")!,
            to: DateMath.parseTimestamp("2026-06-20T23:59:59Z")!)
    }

    @Test
    func decodesSeriesTotalsAndByModel() async throws {
        let client = RecordingHTTPClient(returning: try fixtureData(), status: 200)
        let source = KixSource(
            client: client,
            config: { KixSettings(baseURL: "http://example.test",
                                  usagePath: "/api/usage", keys: ["k1"]) },
            token: { "tok" })

        let snap = await source.snapshot(range: range(), granularity: .day)

        #expect(snap.error == nil)
        #expect(snap.series.count == 3)
        #expect(snap.totals.inputTokens == 1410)
        #expect(snap.totals.outputTokens == 605)
        #expect(snap.totals.reasoningTokens == 2)
        // by_model is sorted by billed tokens desc → opus first.
        #expect(snap.byModel.first?.model == "claude-3-opus")
    }

    @Test
    func decodesCostAndCacheWrites() async throws {
        let client = RecordingHTTPClient(returning: try fixtureData(), status: 200)
        let source = KixSource(
            client: client,
            config: { KixSettings(baseURL: "http://example.test",
                                  usagePath: "/api/usage", keys: ["k1"]) },
            token: { "tok" })

        let snap = await source.snapshot(range: range(), granularity: .day)

        #expect(snap.totals.cacheWriteTokens == 320)
        #expect(abs(snap.totals.costUSD - 0.35) < 1e-9)
        let opus = try #require(snap.byModel.first { $0.model == "claude-3-opus" })
        #expect(opus.cacheWriteTokens == 320)
        #expect(abs(opus.costUSD - 0.35) < 1e-9)
        // Rows that omit the fields default to zero rather than failing.
        let gpt = try #require(snap.byModel.first { $0.model == "gpt-5" })
        #expect(gpt.cacheWriteTokens == 0)
        #expect(gpt.costUSD == 0)
    }

    @Test
    func decodesResourceLimits() async throws {
        let client = RecordingHTTPClient(returning: try fixtureData(), status: 200)
        let source = KixSource(
            client: client, config: { KixSettings() }, token: { "tok" })

        let snap = await source.snapshot(range: range(), granularity: .day)

        // The entry with an unparseable window is dropped; the rest stay.
        #expect(snap.rlimits.count == 2)

        let own = try #require(snap.rlimits.first { $0.isOwn })
        #expect(own.period == "1 month")
        #expect(own.windowStart == DateMath.parseTimestamp("2026-05-31T22:00:00Z"))
        #expect(own.windowEnd == DateMath.parseTimestamp("2026-06-30T22:00:00Z"))
        #expect(own.costUsedUSD == 12.5)
        #expect(own.costLimitUSD == 100)
        #expect(own.requestsUsed == 420)
        #expect(own.requestsLimit == 50000)
        #expect(!own.exceeded)

        let other = try #require(snap.rlimits.first { !$0.isOwn })
        #expect(other.ownerUsername == "ola.normann@uib.no")
        #expect(other.costUsedUSD == nil)
        #expect(other.costLimitUSD == nil)
        #expect(other.exceeded)
    }

    @Test
    func missingResourceLimitsDecodeAsEmpty() async throws {
        // Servers before the rlimits extension omit the field entirely.
        let json = #"{ "series": [], "by_model": [] }"#
        let client = RecordingHTTPClient(returning: Data(json.utf8), status: 200)
        let source = KixSource(
            client: client, config: { KixSettings() }, token: { "tok" })

        let snap = await source.snapshot(range: range(), granularity: .day)
        #expect(snap.error == nil)
        #expect(snap.rlimits.isEmpty)
    }

    @Test
    func todayWindowCarriesOwnLimitsOnly() async throws {
        let client = RecordingHTTPClient(returning: try fixtureData(), status: 200)
        let source = KixSource(
            client: client, config: { KixSettings() }, token: { "tok" })

        let window = try #require(await source.todayWindow())
        #expect(window.limits.map(\.period) == ["1 month"])
    }

    @Test
    func todayWindowCarriesCost() async throws {
        let client = RecordingHTTPClient(returning: try fixtureData(), status: 200)
        let source = KixSource(
            client: client, config: { KixSettings() }, token: { "tok" })

        // The mock returns the fixture regardless of range, so every
        // series row lands in "today"'s totals: 0.25 + 0.1.
        let window = try #require(await source.todayWindow())
        let cost = try #require(window.costUSD)
        #expect(abs(cost - 0.35) < 1e-9)
        #expect(window.label == "Today")
    }

    @Test
    func buildsRequestURLAndAuthHeader() async throws {
        let client = RecordingHTTPClient(returning: try fixtureData(), status: 200)
        let source = KixSource(
            client: client,
            config: { KixSettings(baseURL: "http://example.test/",
                                  usagePath: "api/usage", keys: ["k1", "k2"]) },
            token: { "tok" })

        _ = await source.snapshot(range: range(), granularity: .month)

        let req = try #require(client.requests.first)
        let s = req.url.absoluteString
        #expect(s.hasPrefix("http://example.test/api/usage?"))
        #expect(s.contains("granularity=month"))
        #expect(s.contains("from=2026-06-01"))
        #expect(s.contains("key=k1"))
        #expect(s.contains("key=k2"))
        #expect(req.headers["Authorization"] == "Bearer tok")
    }

    @Test
    func missingTokenYieldsErrorSnapshot() async throws {
        let client = RecordingHTTPClient(returning: Data(), status: 200)
        let source = KixSource(
            client: client, config: { KixSettings() }, token: { nil })

        let snap = await source.snapshot(range: range(), granularity: .day)
        #expect(snap.error?.contains("token") == true)
        #expect(client.requests.isEmpty)
    }

    @Test
    func httpErrorStatusYieldsErrorSnapshot() async throws {
        let client = RecordingHTTPClient(
            returning: Data("nope".utf8), status: 500)
        let source = KixSource(
            client: client, config: { KixSettings() }, token: { "tok" })

        let snap = await source.snapshot(range: range(), granularity: .day)
        #expect(snap.error?.contains("HTTP 500") == true)
        #expect(snap.series.isEmpty)
    }
}
