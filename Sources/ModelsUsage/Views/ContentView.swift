import SwiftUI
import ModelsUsageKit

struct ContentView: View {
    @EnvironmentObject private var model: UsageModel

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

            fontSizeControls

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
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    /// Range presets as a row of buttons (Today / This Week / …); the
    /// active one is highlighted. Custom is intentionally omitted.
    private var rangeButtons: some View {
        HStack(spacing: 4) {
            ForEach(RangePreset.allCases.filter { $0 != .custom }, id: \.self) { preset in
                Button(preset.label) {
                    model.settings.preset = preset
                    model.persistAndRefresh()
                }
                .buttonStyle(.bordered)
                .tint(model.settings.preset == preset ? .accentColor : nil)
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
            SourceDetailView(kind: kind)
        }
    }
}
