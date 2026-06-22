import SwiftUI
import ModelsUsageKit

struct SourceDetailView: View {
    @EnvironmentObject private var model: UsageModel
    let kind: SourceKind

    var body: some View {
        if let snap = model.snapshots[kind] {
            if let error = snap.error {
                ContentUnavailableView {
                    Label("\(kind.displayName) unavailable", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                }
            } else {
                content(snap)
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func content(_ snap: SourceSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            totals(snap.totals)
            sectionCard("Top Models") {
                topModels(snap).frame(height: 200)
            }
            sectionCard("Series") {
                series(snap).frame(maxHeight: .infinity)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func totals(_ t: UsageTotals) -> some View {
        HStack(spacing: 10) {
            StatCard(label: "Requests", value: model.formatter.string(t.requests))
            StatCard(label: "Input tokens", value: model.formatter.string(t.inputTokens))
            StatCard(label: "Output tokens", value: model.formatter.string(t.outputTokens))
            StatCard(label: "Cached tokens", value: model.formatter.string(t.cachedTokens))
            StatCard(label: "Reasoning tokens", value: model.formatter.string(t.reasoningTokens))
        }
    }

    /// A titled, bordered rounded container wrapping a table.
    private func sectionCard<Content: View>(
        _ title: String, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).scaledFont(.title3, weight: .semibold)
            content()
                .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1))
    }

    private func topModels(_ snap: SourceSnapshot) -> some View {
        Table(Array(snap.byModel.prefix(10))) {
            TableColumn("Model") { Text($0.model).scaledFont(.body) }
            TableColumn("Requests") { num($0.requests) }
            TableColumn("Input") { num($0.inputTokens) }
            TableColumn("Output") { num($0.outputTokens) }
            TableColumn("Cached") { num($0.cachedTokens) }
            TableColumn("Reasoning") { num($0.reasoningTokens) }
        }
    }

    private func series(_ snap: SourceSnapshot) -> some View {
        Table(Array(snap.series.prefix(40))) {
            TableColumn("Date") { Text($0.date).scaledFont(.body) }
            TableColumn("Model") { Text($0.model).scaledFont(.body) }
            TableColumn("Requests") { num($0.requests) }
            TableColumn("Input") { num($0.inputTokens) }
            TableColumn("Output") { num($0.outputTokens) }
            TableColumn("Cached") { num($0.cachedTokens) }
            TableColumn("Reasoning") { num($0.reasoningTokens) }
        }
    }

    private func num(_ value: Int) -> some View {
        Text(model.formatter.string(value)).scaledFont(.body).monospacedDigit()
    }
}
