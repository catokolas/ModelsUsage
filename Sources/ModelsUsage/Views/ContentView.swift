import SwiftUI
import ModelsUsageKit

struct ContentView: View {
    @EnvironmentObject private var model: UsageModel
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 0) {
            controls
            Divider()
            tabBar
            Divider()
            // `minHeight: 0` lets this area be shorter than its content
            // (the source tabs' cards have a fixed height). Without it a
            // short window makes the whole stack taller than the window,
            // which then centres it and pushes the controls row and tab
            // bar off the top. Overflow is clipped at the bottom instead.
            content
                .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
                .frame(maxWidth: .infinity)
                .clipped()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // Lets the app delegate reopen this window from a Dock click
        // after it has been closed.
        .onAppear {
            let open = openWindow
            AppDelegate.openMainWindow = { open(id: "main") }
        }
    }

    // MARK: - Controls

    private var controls: some View {
        HStack(spacing: 12) {
            // Granularity + range only drive the per-source tabs; the
            // Summary uses fixed year-to-date windows, so hide them there.
            if model.selectedTab != .summary {
                Picker("Granularity", selection: $model.settings.granularity) {
                    ForEach(Granularity.allCases, id: \.self) { g in
                        Text(g.label).tag(g)
                    }
                }
                .fixedSize()
                .onChange(of: model.settings.granularity) { model.persistAndRefresh() }

                rangeButtons
            }

            Spacer(minLength: 8)

            // When the window is too narrow for the whole row, this is the
            // first thing to give way (truncates, then disappears) so the
            // Granularity/range controls on the left stay put.
            if let last = model.lastRefresh {
                Text("Updated \(last, style: .relative) ago")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(-1)
            }

            // Drop the interval's text label before anything else clips.
            ViewThatFits(in: .horizontal) {
                refreshIntervalMenu(showLabel: true)
                refreshIntervalMenu(showLabel: false)
            }

            Button {
                Task { await model.refreshNow() }
            } label: {
                if model.loadState == .loading {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "arrow.clockwise")
                }
            }
            .help("Refresh now")

            fontSizeControls

            // Per-source settings live inline behind this gear.
            if case .source = model.selectedTab {
                Button {
                    model.showingSettings.toggle()
                } label: {
                    Image(systemName: "gearshape")
                }
                .help("Settings for this source")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        // If the row still overflows, pin it to the leading edge (SwiftUI
        // would otherwise centre it and push Granularity off the left)
        // and clip the overflow on the right.
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
    }

    /// Auto-refresh interval picker (top-right). Default 5 min.
    private func refreshIntervalMenu(showLabel: Bool) -> some View {
        Menu {
            ForEach(UsageModel.refreshOptions, id: \.seconds) { opt in
                Button {
                    model.setRefreshSeconds(opt.seconds)
                } label: {
                    if model.settings.refreshSeconds == opt.seconds {
                        Label(opt.label, systemImage: "checkmark")
                    } else {
                        Text(opt.label)
                    }
                }
            }
        } label: {
            if showLabel {
                Label(model.refreshIntervalLabel, systemImage: "timer")
            } else {
                Image(systemName: "timer")
            }
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Auto-refresh interval — \(model.refreshIntervalLabel)")
    }

    /// Range presets as a row of buttons (Today / This Week / …); the
    /// active one is highlighted. Custom is intentionally omitted.
    ///
    /// Hand-drawn instead of `.buttonStyle(.bordered)` + `.tint`: a native
    /// bordered button's tint desaturates to the same gray as its default
    /// bezel when the window loses key status, making the selected preset
    /// indistinguishable from the rest. Here the unselected buttons stay
    /// unfilled, so the fill-vs-no-fill cue survives regardless of focus;
    /// the fill color itself still follows `controlActiveState` so it
    /// dims to the same gray (`unemphasizedSelectedContentBackgroundColor`)
    /// that the segmented tab bar below uses when the window isn't key.
    private var rangeButtons: some View {
        HStack(spacing: 4) {
            ForEach(RangePreset.allCases.filter { $0 != .custom }, id: \.self) { preset in
                let selected = model.settings.preset == preset
                let isKey = controlActiveState == .key
                Button(preset.label) {
                    model.settings.preset = preset
                    model.persistAndRefresh()
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .foregroundStyle(selected && isKey ? Color.white : Color.primary)
                .background(
                    selected
                        ? (isKey ? Color.accentColor : Color(nsColor: .unemphasizedSelectedContentBackgroundColor))
                        : Color.clear,
                    in: RoundedRectangle(cornerRadius: 6))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(Color(nsColor: .separatorColor), lineWidth: selected ? 0 : 1))
            }
        }
    }

    /// A− / A+ stepper through the font-size ladder.
    private var fontSizeControls: some View {
        HStack(spacing: 2) {
            Button {
                model.decreaseFontSize()
            } label: {
                Image(systemName: "textformat.size.smaller")
            }
            .disabled(!model.canDecreaseFontSize)
            .help("Decrease font size — currently \(model.fontSize.label)")

            Button {
                model.increaseFontSize()
            } label: {
                Image(systemName: "textformat.size.larger")
            }
            .disabled(!model.canIncreaseFontSize)
            .help("Increase font size — currently \(model.fontSize.label)")
        }
    }

    // MARK: - Tabs

    private var tabBar: some View {
        Picker("", selection: $model.selectedTab) {
            ForEach(model.activeTabs, id: \.self) { tab in
                Text(label(for: tab)).tag(tab)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func label(for tab: UsageModel.Tab) -> String {
        switch tab {
        case .summary: return "Summary"
        case .source(let kind):
            let err = model.snapshots[kind]?.error != nil
            return kind.displayName + (err ? " ⚠" : "")
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        switch model.selectedTab {
        case .summary:
            SummaryView()
        case .source(let kind):
            if model.showingSettings {
                InlineSettingsView(kind: kind)
            } else {
                SourceDetailView(kind: kind)
            }
        }
    }
}
