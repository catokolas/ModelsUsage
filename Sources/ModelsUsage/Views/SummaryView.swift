import SwiftUI
import ModelsUsageKit

struct SummaryView: View {
    @EnvironmentObject private var model: UsageModel

    private var activeKinds: [SourceKind] {
        SourceKind.allCases.filter { model.isActive($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !activeKinds.isEmpty {
                // Cards fill the width equally, top-aligned and equal
                // height so they line up regardless of content length.
                HStack(alignment: .top, spacing: 12) {
                    ForEach(activeKinds, id: \.self) { kind in
                        if let window = model.windows[kind] {
                            UsageCardView(
                                title: kind.displayName,
                                window: window,
                                formatter: model.formatter)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(16)
            }

            Divider()

            if model.summary.isEmpty {
                ContentUnavailableView(
                    "No usage yet",
                    systemImage: "chart.bar",
                    description: Text("Enable a source and refresh, or check your settings."))
            } else {
                summaryTable
            }
        }
    }

    private var summaryTable: some View {
        Table(model.summary) {
            TableColumn("Source") { Text($0.source.displayName).scaledFont(.body) }
            TableColumn("Model") { Text($0.model).scaledFont(.body) }
            TableColumn("Today") { num($0.today) }
            TableColumn("This Week") { num($0.thisWeek) }
            TableColumn("This Month") { num($0.thisMonth) }
            TableColumn("This Year") { num($0.thisYear) }
        }
    }

    private func num(_ value: Int) -> some View {
        Text(model.formatter.string(value)).scaledFont(.body).monospacedDigit()
    }
}
