import SwiftUI
import ModelsUsageKit

struct MenuBarContent: View {
    @EnvironmentObject private var model: UsageModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Models Usage") {}.disabled(true)
        Divider()

        // Quick glance: current window per active source.
        ForEach(SourceKind.allCases.filter { model.isActive($0) }, id: \.self) { kind in
            if let window = model.windows[kind] {
                Button(glance(kind, window)) {}.disabled(true)
            }
        }

        Divider()

        Menu("Active sources") {
            ForEach(SourceKind.allCases, id: \.self) { kind in
                Toggle(kind.displayName, isOn: Binding(
                    get: { model.isActive(kind) },
                    set: { model.setActive(kind, $0) }))
            }
        }

        Menu("Number format") {
            ForEach(NumberFormat.allCases, id: \.self) { format in
                Toggle(format.label, isOn: Binding(
                    get: { model.settings.numberFormat == format },
                    set: { if $0 { model.setNumberFormat(format) } }))
            }
        }

        Button("Open Dashboard") {
            NSApp.activate(ignoringOtherApps: true)
            openWindow(id: "main")
            // openWindow no-ops on a minimized window — de-miniaturize
            // explicitly. SwiftUI suffixes the NSWindow identifier, so
            // match by prefix (same as MacSpoonsTweaks).
            for window in NSApp.windows
            where window.identifier?.rawValue.hasPrefix("main") == true
                && window.isMiniaturized {
                window.deminiaturize(nil)
            }
        }
        Button("Refresh Now") {
            Task { await model.refreshNow() }
        }

        Divider()

        Button("Quit Models Usage") {
            NSApplication.shared.terminate(nil)
        }
    }

    private func glance(_ kind: SourceKind, _ window: UsageWindow) -> String {
        let f = model.formatter
        if let pct = window.rateLimitPercent {
            return "\(kind.displayName): \(Int(pct.rounded()))% used"
        }
        if let frac = window.fractionUsed {
            return "\(kind.displayName): \(Int((frac * 100).rounded()))% of quota"
        }
        var text = "\(kind.displayName): \(f.string(window.tokensUsed)) tokens"
        // Append the KIX limit closest to its cap, e.g. "· 13% of 1 month limit".
        if let limit = ResourceLimit.tightest(window.limits) {
            text += limit.exceeded
                ? " · \(limit.period) limit reached"
                : " · \(Int((limit.fractionUsed * 100).rounded()))% of \(limit.period) limit"
        }
        return text
    }
}
