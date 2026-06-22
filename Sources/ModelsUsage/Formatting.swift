import Foundation

/// "2h 5m" / "4m 12s" / "now" style countdown from `now` to `date`.
func countdownString(to date: Date?, from now: Date) -> String? {
    guard let date else { return nil }
    let secs = Int(date.timeIntervalSince(now))
    if secs <= 0 { return "now" }
    let h = secs / 3600
    let m = (secs % 3600) / 60
    let s = secs % 60
    if h > 0 { return "\(h)h \(m)m" }
    if m > 0 { return "\(m)m \(s)s" }
    return "\(s)s"
}
