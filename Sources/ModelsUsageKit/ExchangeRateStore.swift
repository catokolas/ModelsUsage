import Foundation

/// A fetched USD→NOK spot rate plus the day it was fetched, persisted so
/// the app hits Norges Bank at most once a day.
public struct CachedExchangeRate: Codable, Sendable, Equatable {
    /// How many NOK one USD buys.
    public var usdToNok: Double
    /// The observation's own date ("YYYY-MM-DD"), as reported by the API.
    public var observed: String
    /// The local day we fetched on ("YYYY-MM-DD") — the staleness key.
    public var fetchedDay: String

    public init(usdToNok: Double, observed: String, fetchedDay: String) {
        self.usdToNok = usdToNok
        self.observed = observed
        self.fetchedDay = fetchedDay
    }
}

/// Supplies the USD→NOK rate used to render costs when the app is in the
/// Norwegian number format. Fetches Norges Bank's daily spot rate at most
/// once per day, caches it on disk, and degrades gracefully: a failed
/// fetch reuses the last good rate, and a cold cache falls back to a
/// hardcoded approximation rather than blocking the UI.
public actor ExchangeRateStore {

    /// Used only when we've never successfully fetched a rate. Rough
    /// mid-2020s level; a real rate replaces it on the first refresh.
    public static let fallbackUSDToNOK = 10.0

    /// Norges Bank's open data API. CSV keeps the parsing trivial next to
    /// their SDMX-JSON payload; the last column is the observation value.
    public static let endpoint = URL(
        string: "https://data.norges-bank.no/api/data/EXR/B.USD.NOK.SP"
            + "?format=csv&lastNObservations=1")!

    public nonisolated let fileURL: URL
    private let client: any HTTPClient
    private var cached: CachedExchangeRate?
    /// The single in-flight fetch, shared by concurrent callers.
    private var inFlight: Task<CachedExchangeRate?, Never>?

    public init(client: any HTTPClient, fileURL: URL) {
        self.client = client
        self.fileURL = fileURL
        if let data = try? Data(contentsOf: fileURL) {
            self.cached = try? JSONDecoder().decode(
                CachedExchangeRate.self, from: data)
        }
    }

    /// Convenience: the standard cache location under Application Support.
    public init(client: any HTTPClient) {
        let base = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let url = base
            .appendingPathComponent("ModelsUsage", isDirectory: true)
            .appendingPathComponent("cache", isDirectory: true)
            .appendingPathComponent("fx-usd-nok.json")
        self.init(client: client, fileURL: url)
    }

    /// The last known rate without touching the network.
    public var currentRate: Double {
        cached?.usdToNok ?? Self.fallbackUSDToNOK
    }

    /// Today's rate, fetching only if the cache is from an earlier day.
    /// Never throws: on any failure the cached (or fallback) rate is used.
    @discardableResult
    public func usdToNok(now: Date = Date()) async -> Double {
        let today = DateMath.isoDay(now)
        if let entry = cached, entry.fetchedDay == today { return entry.usdToNok }
        // Concurrent callers share one fetch rather than stacking requests.
        if let task = inFlight { return await task.value?.usdToNok ?? currentRate }

        let task = Task { [client] () -> CachedExchangeRate? in
            guard let (data, status) = try? await client.get(
                url: Self.endpoint, headers: [:], timeout: 10),
                (200...299).contains(status),
                let parsed = Self.parseCSV(data)
            else { return nil }
            return CachedExchangeRate(
                usdToNok: parsed.rate, observed: parsed.date,
                fetchedDay: today)
        }
        inFlight = task
        let fetched = await task.value
        inFlight = nil

        guard let fetched else { return currentRate }
        cached = fetched
        persist(fetched)
        return fetched.usdToNok
    }

    /// Parse Norges Bank's CSV: a `;`-separated header naming the columns,
    /// then one observation row. We locate `TIME_PERIOD` / `OBS_VALUE` by
    /// name rather than position so extra columns don't break us.
    nonisolated static func parseCSV(_ data: Data) -> (rate: Double, date: String)? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        let lines = text.split(whereSeparator: \.isNewline)
        guard lines.count >= 2 else { return nil }
        let header = lines[0].split(separator: ";", omittingEmptySubsequences: false)
            .map { unquote($0) }
        guard let valueIndex = header.firstIndex(of: "OBS_VALUE") else { return nil }
        let dateIndex = header.firstIndex(of: "TIME_PERIOD")

        // Take the last row, so `lastNObservations` > 1 still yields the
        // most recent rate.
        for line in lines.dropFirst().reversed() {
            let fields = line.split(separator: ";", omittingEmptySubsequences: false)
                .map { unquote($0) }
            guard fields.count > valueIndex,
                  let rate = Double(fields[valueIndex]), rate > 0
            else { continue }
            let date = dateIndex.map { fields.count > $0 ? fields[$0] : "" } ?? ""
            return (rate, date)
        }
        return nil
    }

    private nonisolated static func unquote(_ field: Substring) -> String {
        var s = field.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("\""), s.hasSuffix("\""), s.count >= 2 {
            s = String(s.dropFirst().dropLast())
        }
        return s
    }

    private func persist(_ entry: CachedExchangeRate) {
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(entry) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
