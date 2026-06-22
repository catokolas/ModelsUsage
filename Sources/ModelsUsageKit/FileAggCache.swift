import Foundation

/// A cached per-file aggregate: the day-resolution (date + model) rows
/// parsed out of one append-only log file, tagged with the file's mtime
/// and size so we can detect staleness cheaply.
public struct CachedFileAgg: Codable, Sendable, Equatable {
    public var mtime: Double
    public var size: Int
    public var rows: [UsageRow]

    public init(mtime: Double, size: Int, rows: [UsageRow]) {
        self.mtime = mtime
        self.size = size
        self.rows = rows
    }
}

/// Persistent cache mapping a log-file path to its day-resolution
/// aggregate. Lets `ClaudeSource` / `CodexSource` skip re-parsing files
/// that haven't changed since last run. Append-only logs mean a file
/// whose (mtime, size) is unchanged can be trusted verbatim.
public final class FileAggCache: @unchecked Sendable {
    public let fileURL: URL
    private let lock = NSLock()
    private var entries: [String: CachedFileAgg]

    /// Bump when the row shape or parsing logic changes, to invalidate
    /// stale on-disk caches.
    private static let version = 1

    private struct Persisted: Codable {
        var version: Int
        var entries: [String: CachedFileAgg]
    }

    public init(fileURL: URL) {
        self.fileURL = fileURL
        if let data = try? Data(contentsOf: fileURL),
           let persisted = try? JSONDecoder().decode(Persisted.self, from: data),
           persisted.version == Self.version {
            self.entries = persisted.entries
        } else {
            self.entries = [:]
        }
    }

    /// Convenience: a named cache file under Application Support.
    public convenience init(name: String) {
        let base = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let url = base
            .appendingPathComponent("ModelsUsage", isDirectory: true)
            .appendingPathComponent("cache", isDirectory: true)
            .appendingPathComponent("\(name).json")
        self.init(fileURL: url)
    }

    /// Return the cached rows for `file` if the cache entry matches its
    /// current (mtime, size); otherwise nil.
    public func cached(for file: LogFile) -> [UsageRow]? {
        lock.lock(); defer { lock.unlock() }
        guard let entry = entries[file.url.path],
              entry.size == file.size,
              abs(entry.mtime - file.modified.timeIntervalSince1970) < 0.5
        else { return nil }
        return entry.rows
    }

    /// Record the parsed day rows for `file`.
    public func store(_ rows: [UsageRow], for file: LogFile) {
        lock.lock(); defer { lock.unlock() }
        entries[file.url.path] = CachedFileAgg(
            mtime: file.modified.timeIntervalSince1970,
            size: file.size,
            rows: rows)
    }

    /// Persist to disk (best-effort).
    public func flush() {
        lock.lock()
        let snapshot = Persisted(version: Self.version, entries: entries)
        lock.unlock()
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(snapshot) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
