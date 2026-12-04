import Foundation

/// Derives a window quota from a percentage the provider reports, so the
/// app's gauge can be lined up with the real limit.
///
/// Claude Code writes no limit or rate-limit data locally, so the Claude
/// 5-hour quota can't be detected. Instead the user runs `/usage` in Claude
/// Code, reads "Current session: N% used", and the quota becomes the
/// cost-weighted tokens the app counts for the same window divided by N%.
public enum QuotaCalibration {
    /// Lowest percentage accepted. `/usage` shows whole percents, so at
    /// small values rounding dominates (±0.5 point at 1% is ±50%).
    public static let minimumPercent: Double = 1

    /// Percentage at which the result is precise enough to trust without a
    /// warning (±0.5 point of rounding is then within ±5%).
    public static let recommendedPercent: Double = 10

    /// The quota such that `tokensUsed` is `percentUsed`% of it, or nil
    /// when there's no usage to scale from or the percentage is out of
    /// range.
    public static func quota(tokensUsed: Int, percentUsed: Double) -> Int? {
        guard tokensUsed > 0,
              percentUsed.isFinite,
              percentUsed >= minimumPercent, percentUsed <= 100
        else { return nil }
        return Int((Double(tokensUsed) * 100 / percentUsed).rounded())
    }
}
