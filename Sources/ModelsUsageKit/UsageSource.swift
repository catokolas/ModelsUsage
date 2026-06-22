import Foundation

/// Anything that can produce a usage snapshot for a date range.
///
/// The three concrete sources (`KixSource`, `ClaudeSource`,
/// `CodexSource`) all conform. Each owns its own I/O dependency
/// (`HTTPClient` or `SessionLogStore`) so they can be unit-tested
/// without network or `~` access.
public protocol UsageSource: Sendable {
    var kind: SourceKind { get }

    /// Fetch + aggregate usage for `range` at `granularity`.
    ///
    /// Conformers should not throw for ordinary "no data / server
    /// unreachable" situations — they should return a snapshot with
    /// `error` set — so one failing source never aborts a whole refresh.
    func snapshot(
        range: DateRange,
        granularity: Granularity
    ) async -> SourceSnapshot
}
