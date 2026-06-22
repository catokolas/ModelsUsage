import Foundation
import Testing
@testable import ModelsUsageKit

@Suite("FileAggCache")
struct FileAggCacheTests {

    private func tempURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("cache.json")
    }

    private func file(size: Int) -> LogFile {
        LogFile(
            url: URL(fileURLWithPath: "/logs/a.jsonl"),
            modified: Date(timeIntervalSince1970: 1_000_000),
            size: size)
    }

    @Test
    func storesAndReturnsRowsForMatchingFile() {
        let cache = FileAggCache(fileURL: tempURL())
        let f = file(size: 10)
        let rows = [UsageRow(date: "2026-06-20", model: "m", inputTokens: 5)]
        cache.store(rows, for: f)
        #expect(cache.cached(for: f) == rows)
    }

    @Test
    func invalidatesWhenSizeChanges() {
        let cache = FileAggCache(fileURL: tempURL())
        cache.store([UsageRow(date: "d", model: "m")], for: file(size: 10))
        #expect(cache.cached(for: file(size: 20)) == nil)
    }

    @Test
    func persistsAcrossInstances() {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let f = file(size: 10)
        let rows = [UsageRow(date: "2026-06-20", model: "m", outputTokens: 7)]

        let first = FileAggCache(fileURL: url)
        first.store(rows, for: f)
        first.flush()

        let second = FileAggCache(fileURL: url)
        #expect(second.cached(for: f) == rows)
    }
}
