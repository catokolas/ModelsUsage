import SwiftUI
import ModelsUsageKit

struct SettingsView: View {
    @EnvironmentObject private var model: UsageModel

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
            Section("KIX") {
                TextField("Base URL", text: $model.settings.kix.baseURL)
                TextField("Usage path", text: $model.settings.kix.usagePath)
                SecureField("Bearer token", text: $model.kixToken)
                TextField("Key filter (comma-separated)", text: keysText)
            }

            Section("Quotas") {
                LabeledContent("Claude 5h quota (cost-weighted tokens)") {
                    TextField("", value: $model.settings.claudeQuotaTokens, format: .number)
                        .frame(width: 120)
                }
                LabeledContent("Codex window quota (tokens, 0 = none)") {
                    TextField("", value: $model.settings.codexQuotaTokens, format: .number)
                        .frame(width: 120)
                }
            }

            Section("Display") {
                Picker("Number format", selection: $model.settings.numberFormat) {
                    ForEach(NumberFormat.allCases, id: \.self) { f in
                        Text(f.label).tag(f)
                    }
                }
                LabeledContent("Refresh interval (seconds)") {
                    TextField("", value: $model.settings.refreshSeconds, format: .number)
                        .frame(width: 120)
                }
            }

            Section {
                Button("Save & Refresh") {
                    model.persistAndRefresh()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .padding()
        // Read the stored KIX token only now — this is the one place that
        // intentionally triggers the Keychain-access prompt.
        .onAppear { model.loadKixTokenIfNeeded() }
    }
}
