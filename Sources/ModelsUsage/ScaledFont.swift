import SwiftUI
import ModelsUsageKit

// MARK: - Environment key

private struct AppFontScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1.0
}

extension EnvironmentValues {
    /// Multiplier applied to every `.scaledFont(_:)` call. Driven by the
    /// user's `FontSizePreset` via the A−/A+ controls.
    var appFontScale: CGFloat {
        get { self[AppFontScaleKey.self] }
        set { self[AppFontScaleKey.self] = newValue }
    }
}

// MARK: - FontSizePreset → SwiftUI

extension FontSizePreset {
    /// Point-size multiplier. Tuned so the steps are visibly distinct.
    var sizeScale: CGFloat {
        switch self {
        case .standard: return 1.0
        case .large:    return 1.2
        case .xLarge:   return 1.4
        case .xxLarge:  return 1.65
        }
    }

    /// Dynamic Type hint — honoured by SwiftUI controls (incl. `Table`
    /// headers) that we can't reach with `.scaledFont`.
    var dynamicTypeSize: DynamicTypeSize {
        switch self {
        case .standard: return .large
        case .large:    return .xLarge
        case .xLarge:   return .xxxLarge
        case .xxLarge:  return .accessibility2
        }
    }
}

// MARK: - Scaled font modifier

/// Closed set of text styles the app uses. Each maps to a baseline point
/// size that the modifier multiplies by the current `\.appFontScale`.
/// macOS SwiftUI honours `.dynamicTypeSize` inconsistently, so explicit
/// point-size math gives predictable scaling.
enum AppFontStyle {
    case caption2, caption, footnote, body, headline, title3, title2

    var baseSize: CGFloat {
        switch self {
        case .caption2: return 10
        case .caption:  return 11
        case .footnote: return 12
        case .body:     return 13
        case .headline: return 13   // bold via weight, not size
        case .title3:   return 15
        case .title2:   return 17
        }
    }

    var defaultWeight: Font.Weight {
        switch self {
        case .headline: return .semibold
        default:        return .regular
        }
    }
}

extension View {
    /// Drop-in replacement for `.font(...)` that scales with the user's
    /// font-size preset.
    func scaledFont(_ style: AppFontStyle, weight: Font.Weight? = nil) -> some View {
        modifier(ScaledFontModifier(style: style, weight: weight))
    }
}

private struct ScaledFontModifier: ViewModifier {
    @Environment(\.appFontScale) private var scale: CGFloat
    let style: AppFontStyle
    let weight: Font.Weight?

    func body(content: Content) -> some View {
        content.font(.system(
            size: style.baseSize * scale,
            weight: weight ?? style.defaultWeight))
    }
}
