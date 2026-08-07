import Foundation

/// Compact-number rendering style.
public enum NumberFormat: String, Codable, CaseIterable, Sendable {
    case auto
    case us
    case no

    public var label: String {
        switch self {
        // The style also picks the currency costs are shown in.
        case .auto: return "Automatic"
        case .us:   return "US (1.2M, $)"
        case .no:   return "Norwegian (1,2 mill., kr)"
        }
    }
}

/// Formats token counts compactly, US- or Norwegian-style. Deterministic
/// (does not depend on the process locale) so tests are stable; `auto`
/// resolution against the system locale happens once at construction.
public struct CompactNumberFormatter: Sendable {
    public let style: NumberFormat
    /// Rate used to render costs in kroner when the style is Norwegian.
    /// The sources report USD, so US style needs no conversion.
    public let usdToNok: Double

    public init(
        _ style: NumberFormat = .auto,
        locale: Locale = .current,
        usdToNok: Double = ExchangeRateStore.fallbackUSDToNOK
    ) {
        self.usdToNok = usdToNok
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

    /// Formats a cost given in USD, in the currency implied by the number
    /// format: dollars for US style, kroner (converted at `usdToNok`) for
    /// Norwegian style. Three decimals below one unit — KIX day costs are
    /// often fractions of a cent — two above.
    public func currency(_ usd: Double) -> String {
        let nok = style == .no
        if usd == 0 { return nok ? "kr 0" : "$0" }
        let value = nok ? usd * usdToNok : usd
        let digits = Swift.abs(value) < 1 ? 3 : 2
        var s = String(format: "%.\(digits)f", value)
        if nok { s = s.replacingOccurrences(of: ".", with: ",") }
        // Keep the sign outside the symbol: "-$0.12", not "$-0.12".
        let negative = s.hasPrefix("-")
        if negative { s.removeFirst() }
        let symbol = nok ? "kr " : "$"
        return (negative ? "-" : "") + symbol + s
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
