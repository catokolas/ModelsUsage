import Foundation
import Testing
@testable import ModelsUsageKit

@Suite("ExchangeRateStore")
struct ExchangeRateStoreTests {

    /// A trimmed copy of Norges Bank's CSV response shape.
    private let csv = """
        FREQ;Frequency;BASE_CUR;Base Currency;QUOTE_CUR;Quote Currency;TENOR;\
        Tenor;DECIMALS;CALCULATED;UNIT_MULT;Unit Multiplier;COLLECTION;\
        Collection Indicator;TIME_PERIOD;OBS_VALUE
        B;Business;USD;US dollar;NOK;Norwegian krone;SP;Spot;4;false;0;Units;\
        C;ECB concertation time 14:15 CET;2026-08-06;9.5307
        """

    private func tempURL() -> URL {
        URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("fx-\(UUID().uuidString).json")
    }

    @Test
    func parsesNorgesBankCSV() throws {
        let parsed = try #require(
            ExchangeRateStore.parseCSV(Data(csv.utf8)))
        #expect(abs(parsed.rate - 9.5307) < 1e-9)
        #expect(parsed.date == "2026-08-06")
    }

    @Test
    func parseRejectsGarbage() {
        #expect(ExchangeRateStore.parseCSV(Data("nonsense".utf8)) == nil)
        // Header present but no usable observation row.
        #expect(ExchangeRateStore.parseCSV(Data("TIME_PERIOD;OBS_VALUE\n;\n".utf8)) == nil)
    }

    @Test
    func fetchesOncePerDayAndPersists() async throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let client = RecordingHTTPClient(returning: Data(csv.utf8), status: 200)
        let store = ExchangeRateStore(client: client, fileURL: url)

        let first = await store.usdToNok()
        #expect(abs(first - 9.5307) < 1e-9)
        // Same day → served from memory, no second request.
        let second = await store.usdToNok()
        #expect(abs(second - 9.5307) < 1e-9)
        #expect(client.requests.count == 1)

        // A fresh store reads the persisted rate off disk.
        let reloaded = ExchangeRateStore(
            client: RecordingHTTPClient(failing: URLError(.notConnectedToInternet)),
            fileURL: url)
        #expect(abs(await reloaded.currentRate - 9.5307) < 1e-9)
    }

    @Test
    func refetchesOnANewDay() async throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let client = RecordingHTTPClient(returning: Data(csv.utf8), status: 200)
        let store = ExchangeRateStore(client: client, fileURL: url)

        let day = try #require(DateMath.parseTimestamp("2026-08-06T12:00:00Z"))
        _ = await store.usdToNok(now: day)
        _ = await store.usdToNok(now: day.addingTimeInterval(48 * 3600))
        #expect(client.requests.count == 2)
    }

    @Test
    func failedFetchFallsBackToStaleThenConstant() async throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }

        // Cold cache + transport error → the hardcoded fallback.
        let offline = ExchangeRateStore(
            client: RecordingHTTPClient(failing: URLError(.timedOut)),
            fileURL: url)
        let cold = await offline.usdToNok()
        #expect(cold == ExchangeRateStore.fallbackUSDToNOK)

        // Warm cache from disk + HTTP error → the last good rate.
        let good = ExchangeRateStore(
            client: RecordingHTTPClient(returning: Data(csv.utf8), status: 200),
            fileURL: url)
        _ = await good.usdToNok()
        let broken = ExchangeRateStore(
            client: RecordingHTTPClient(returning: Data("oops".utf8), status: 500),
            fileURL: url)
        let stale = await broken.usdToNok()
        #expect(abs(stale - 9.5307) < 1e-9)
    }
}
