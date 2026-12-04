import Foundation
import CoreGraphics

/// Approximate a column width that fits its header and longest cell text.
/// SwiftUI's `Table` doesn't auto-fit to content, so we estimate from the
/// longest string (scaled by the font preset) and leave room for cell
/// padding + the sort indicator.
func tableColumnWidth(
    header: String, contents: [String], scale: CGFloat
) -> CGFloat {
    let longest = ([header] + contents).map(\.count).max() ?? header.count
    let perChar: CGFloat = 8.5
    return CGFloat(longest) * perChar * scale + 34
}

/// "3d 4h" / "2h 5m" / "4m 12s" / "now" style countdown from `now` to
/// `date`. Days appear for long windows such as monthly KIX limits.
func countdownString(to date: Date?, from now: Date) -> String? {
    guard let date else { return nil }
    let secs = Int(date.timeIntervalSince(now))
    if secs <= 0 { return "now" }
    let d = secs / 86_400
    if d > 0 { return "\(d)d \((secs % 86_400) / 3600)h" }
    let h = secs / 3600
    let m = (secs % 3600) / 60
    let s = secs % 60
    if h > 0 { return "\(h)h \(m)m" }
    if m > 0 { return "\(m)m \(s)s" }
    return "\(s)s"
}
