import Foundation

/// Compact-number rendering style.
public enum NumberFormat: String, Codable, CaseIterable, Sendable {
    case auto
    case us
    case no

    public var label: String {
        switch self {
        case .auto: return "Automatic"
        case .us:   return "US (1.2M)"
        case .no:   return "Norwegian (1,2 mill.)"
        }
    }
}

/// Formats token counts compactly, US- or Norwegian-style. Deterministic
/// (does not depend on the process locale) so tests are stable; `auto`
/// resolution against the system locale happens once at construction.
public struct CompactNumberFormatter: Sendable {
    public let style: NumberFormat

    public init(_ style: NumberFormat = .auto, locale: Locale = .current) {
        if style == .auto {
            let lang = locale.identifier.lowercased()
            self.style = (lang.hasPrefix("nb") || lang.hasPrefix("nn")
                          || lang.hasPrefix("no")) ? .no : .us
        } else {
            self.style = style
        }
    }

    public func string(_ value: Int) -> String {
        let n = Double(value)
        let abs = Swift.abs(n)
        switch style {
        case .us:
            if abs >= 1e9 { return scaled(n / 1e9) + "B" }
            if abs >= 1e6 { return scaled(n / 1e6) + "M" }
            if abs >= 1e3 { return scaled(n / 1e3) + "K" }
            return String(value)
        case .no:
            if abs >= 1e9 { return scaled(n / 1e9) + " mrd." }
            if abs >= 1e6 { return scaled(n / 1e6) + " mill." }
            if abs >= 1e3 { return scaled(n / 1e3) + "k" }
            return String(value)
        case .auto:
            // Resolved in init; this branch is unreachable.
            return String(value)
        }
    }

    /// Round to at most one decimal, trim a trailing ".0", and use the
    /// locale-appropriate decimal separator.
    private func scaled(_ v: Double) -> String {
        let rounded = (v * 10).rounded() / 10
        var s = String(format: "%.1f", rounded)
        if s.hasSuffix(".0") { s.removeLast(2) }
        if style == .no { s = s.replacingOccurrences(of: ".", with: ",") }
        return s
    }
}
