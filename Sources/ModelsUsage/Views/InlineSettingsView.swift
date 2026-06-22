import SwiftUI
import ModelsUsageKit

/// Per-source settings shown inline in the window pane (no separate
/// Settings window), opened via the gear button on a source tab.
struct InlineSettingsView: View {
    @EnvironmentObject private var model: UsageModel
    let kind: SourceKind

    private var keysText: Binding<String> {
        Binding(
            get: { model.settings.kix.keys.joined(separator: ", ") },
            set: { new in
                model.settings.kix.keys = new
                    .split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
            })
    }

    var body: some View {
        Form {
            switch kind {
            case .kix:    kixSection
            case .claude: claudeSection
            case .codex:  codexSection
            }

            Section {
                HStack {
                    Button("Cancel") { model.showingSettings = false }
                    Spacer()
                    Button("Save & Refresh") {
                        model.showingSettings = false
                        model.persistAndRefresh()
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: 560, alignment: .leading)
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // Read the stored token only when the KIX editor opens — the one
        // place that intentionally touches the Keychain.
        .onAppear { if kind == .kix { model.loadKixTokenIfNeeded() } }
    }

    private var kixSection: some View {
        Section("KIX server") {
            TextField("Base URL", text: $model.settings.kix.baseURL)
            TextField("Usage path", text: $model.settings.kix.usagePath)
            SecureField("Bearer token", text: $model.kixToken)
            TextField("Key filter (comma-separated, optional)", text: keysText)
        }
    }

    private var claudeSection: some View {
        Section("Claude Code") {
            LabeledContent("5-hour quota (cost-weighted tokens, 0 = none)") {
                TextField("", value: $model.settings.claudeQuotaTokens, format: .number)
                    .frame(width: 130)
            }
        }
    }

    private var codexSection: some View {
        Section("Codex") {
            LabeledContent("Window quota (tokens, 0 = none)") {
                TextField("", value: $model.settings.codexQuotaTokens, format: .number)
                    .frame(width: 130)
            }
        }
    }
}
