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
        Section {
            LabeledContent("5-hour quota (cost-weighted tokens, 0 = none)") {
                TextField("", value: $model.settings.claudeQuotaTokens, format: .number)
                    .frame(width: 130)
            }
            if model.claudeAccount.usageBased {
                Text("Your seat is usage-based with no session limit, so the quota is ignored and the card shows estimated spend instead.")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
            } else {
                calibrationRow
            }
        } header: {
            Text("Claude Code")
        }
    }

    /// Percentage typed from Claude Code's `/usage` ("Current session").
    @State private var sessionPercent: Double?

    private var sessionTokens: Int { model.windows[.claude]?.tokensUsed ?? 0 }

    private var calibratedQuota: Int? {
        sessionPercent.flatMap {
            QuotaCalibration.quota(tokensUsed: sessionTokens, percentUsed: $0)
        }
    }

    /// Line the gauge up with Claude's real limit: the app can't read the
    /// limit, but `/usage` reports the same window as a percentage.
    @ViewBuilder
    private var calibrationRow: some View {
        LabeledContent("Calibrate from /usage (current session %)") {
            HStack {
                TextField("%", value: $sessionPercent, format: .number)
                    .frame(width: 60)
                Button("Apply") {
                    if let quota = calibratedQuota {
                        model.settings.claudeQuotaTokens = quota
                        sessionPercent = nil
                    }
                }
                .disabled(calibratedQuota == nil)
            }
        }
        Group {
            if sessionTokens == 0 {
                Text("No Claude usage in the current 5-hour window yet. Use Claude Code for a while, then calibrate.")
            } else if let quota = calibratedQuota {
                let f = model.formatter
                let warning = (sessionPercent ?? 0) < QuotaCalibration.recommendedPercent
                    ? " Below \(Int(QuotaCalibration.recommendedPercent))% the result is imprecise; calibrate again later in the session."
                    : ""
                Text("\(f.string(sessionTokens)) tokens counted in this window → quota \(f.string(quota)).\(warning)")
            } else {
                Text("Run /usage in Claude Code and enter its “Current session” percentage. The app counts \(model.formatter.string(sessionTokens)) cost-weighted tokens in this window and sets the quota so the card shows the same percentage. Then Save & Refresh.")
            }
        }
        .scaledFont(.caption)
        .foregroundStyle(.secondary)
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
