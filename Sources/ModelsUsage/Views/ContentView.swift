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
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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

            Spacer()

            if let last = model.lastRefresh {
                Text("Updated \(last, style: .relative) ago")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
            }

            refreshIntervalMenu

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
    }

    /// Auto-refresh interval picker (top-right). Default 5 min.
    private var refreshIntervalMenu: some View {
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
            Label(model.refreshIntervalLabel, systemImage: "timer")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Auto-refresh interval")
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
