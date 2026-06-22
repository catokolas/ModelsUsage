import Foundation

/// A discovered log file with the metadata the parsers need to decide
/// whether to (re)read it.
public struct LogFile: Sendable, Equatable {
    public var url: URL
    public var modified: Date
    public var size: Int

    public init(url: URL, modified: Date, size: Int) {
        self.url = url
        self.modified = modified
        self.size = size
    }
}

/// Abstraction over the on-disk session logs that Claude and Codex
/// write. Behind a protocol so the parsers test against in-memory
/// fixtures instead of touching `~/.claude` / `~/.codex`.
public protocol SessionLogStore: Sendable {
    /// Files under `root` (recursively) whose last path component contains
    /// `nameContains` and ends with `suffix`. Returns `[]` if `root` is
    /// missing. Order is unspecified.
    func files(root: URL, nameContains: String, suffix: String) -> [LogFile]

    /// The lines of a file, newline-split, with line terminators removed.
    /// Returns `[]` on any read error.
    func lines(of file: URL) -> [String]
}

/// Production store backed by `FileManager`.
public struct FileSystemSessionLogStore: SessionLogStore {
    public init() {}

    public func files(
        root: URL,
        nameContains: String,
        suffix: String
    ) -> [LogFile] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        var result: [LogFile] = []
        for case let url as URL in enumerator {
            let name = url.lastPathComponent
            guard name.hasSuffix(suffix),
                  nameContains.isEmpty || name.contains(nameContains)
            else { continue }
            let values = try? url.resourceValues(
                forKeys: [.contentModificationDateKey, .fileSizeKey])
            let modified = values?.contentModificationDate ?? .distantPast
            let size = values?.fileSize ?? 0
            result.append(LogFile(url: url, modified: modified, size: size))
        }
        return result
    }

    public func lines(of file: URL) -> [String] {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else {
            return []
        }
        // `omittingEmptySubsequences` drops the trailing newline's empty tail.
        return text.split(
            separator: "\n", omittingEmptySubsequences: true
        ).map(String.init)
    }
}

/// In-memory store for tests.
public final class InMemorySessionLogStore: SessionLogStore, @unchecked Sendable {
    public struct Entry: Sendable {
        public var file: LogFile
        public var lines: [String]
        public init(file: LogFile, lines: [String]) {
            self.file = file
            self.lines = lines
        }
    }

    private let entries: [Entry]

    public init(entries: [Entry]) {
        self.entries = entries
    }

    public func files(
        root: URL,
        nameContains: String,
        suffix: String
    ) -> [LogFile] {
        let rootPath = root.path.hasSuffix("/") ? root.path : root.path + "/"
        return entries.compactMap { entry in
            let path = entry.file.url.path
            let name = entry.file.url.lastPathComponent
            guard path.hasPrefix(rootPath),
                  name.hasSuffix(suffix),
                  nameContains.isEmpty || name.contains(nameContains)
            else { return nil }
            return entry.file
        }
    }

    public func lines(of file: URL) -> [String] {
        entries.first { $0.file.url == file }?.lines ?? []
    }
}
