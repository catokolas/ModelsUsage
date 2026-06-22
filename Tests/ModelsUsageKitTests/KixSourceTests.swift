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
