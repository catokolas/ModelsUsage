import SwiftUI
import ModelsUsageKit

struct SummaryView: View {
    @EnvironmentObject private var model: UsageModel

    @State private var sort =
        [KeyPathComparator(\SummaryRow.thisYear, order: .reverse)]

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
                                formatter: model.formatter,
                                fillHeight: true)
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
        // Drop rows with no billed usage in any window (thisYear is the
        // superset of today/week/month, so 0 there means all zero).
        let rows = model.summary.filter { $0.thisYear != 0 }.sorted(using: sort)
        return Table(rows, sortOrder: $sort) {
            TableColumn("Source", value: \.source.rawValue) {
                Text($0.source.displayName).scaledFont(.body)
            }
            .width(min: w("Source", rows.map(\.source.displayName)))
            TableColumn("Model", value: \.model) { Text($0.model).scaledFont(.body) }
                .width(min: w("Model", rows.map(\.model)))
            TableColumn("Today", value: \.today) { num($0.today) }
                .width(min: w("Today", rows.map { fmt($0.today) }))
            TableColumn("This Week", value: \.thisWeek) { num($0.thisWeek) }
                .width(min: w("This Week", rows.map { fmt($0.thisWeek) }))
            TableColumn("This Month", value: \.thisMonth) { num($0.thisMonth) }
                .width(min: w("This Month", rows.map { fmt($0.thisMonth) }))
            TableColumn("This Year", value: \.thisYear) { num($0.thisYear) }
                .width(min: w("This Year", rows.map { fmt($0.thisYear) }))
        }
    }

    private func fmt(_ value: Int) -> String { model.formatter.string(value) }

    private func num(_ value: Int) -> some View {
        Text(fmt(value)).scaledFont(.body).monospacedDigit()
    }

    private func w(_ header: String, _ contents: [String]) -> CGFloat {
        tableColumnWidth(header: header, contents: contents,
                         scale: model.fontSize.sizeScale)
    }
}
