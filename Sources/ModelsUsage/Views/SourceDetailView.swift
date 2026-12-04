import SwiftUI
import ModelsUsageKit

struct SourceDetailView: View {
    @EnvironmentObject private var model: UsageModel
    let kind: SourceKind

    @State private var topSort =
        [KeyPathComparator(\UsageRow.inputTokens, order: .reverse)]
    @State private var seriesSort =
        [KeyPathComparator(\UsageRow.date, order: .forward)]

    var body: some View {
        if let snap = model.snapshots[kind] {
            if let error = snap.error {
                ContentUnavailableView {
                    Label("\(kind.displayName) unavailable", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                    if kind == .kix {
                        Text("Use the gear button in the top-right to set the KIX server URL and bearer token.")
                    }
                } actions: {
                    Button("Configure \(kind.displayName)…") { model.openSettings() }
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
            if let window = snap.window ?? model.windows[kind] {
                // The same live usage card shown on Summary, full width.
                UsageCardView(
                    title: kind.displayName,
                    window: window,
                    formatter: model.formatter)
            }
            if kind == .claude, model.claudeAccount.plan != .unknown {
                accountRow(model.claudeAccount)
            }
            // Admins filtering on other users' keys also get those users'
            // limits; the bearer user's own are already on the card above.
            let otherLimits = snap.rlimits.filter { !$0.isOwn }
            if !otherLimits.isEmpty {
                sectionCard("Other users' limits") {
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(otherLimits) { limit in
                                ResourceLimitView(
                                    limit: limit, formatter: model.formatter,
                                    now: context.date, showOwner: true)
                            }
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            totals(snap.totals)
            sectionCard("Top Models") {
                topModels(snap)
            }
            .fixedSize(horizontal: false, vertical: true)
            sectionCard("Series") {
                series(snap).frame(maxHeight: .infinity)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// Compact read-out of the detected Claude account: plan, org, seat
    /// tier, and whether usage-based billing / extra usage applies.
    private func accountRow(_ account: ClaudeAccount) -> some View {
        var plan = account.plan.displayName
        if let seat = account.seatDisplayName, !account.usageBased {
            plan += " (\(seat))"
        }
        var parts: [String] = ["Plan: \(plan)"]
        if let org = account.organizationName, !org.isEmpty {
            parts.append(org)
        }
        switch account.billing {
        case .usageBased: parts.append("usage-based, no session limits")
        case .seatBased:  parts.append("seat-based, 5-hour and weekly limits")
        case .unknown:    break
        }
        if account.hasExtraUsage {
            parts.append("extra usage enabled")
        } else if account.extraUsageDisabledByOrg {
            parts.append("extra usage disabled by organization")
        }
        return HStack(spacing: 8) {
            Image(systemName: "person.crop.circle")
                .foregroundStyle(.secondary)
            Text(parts.joined(separator: " · "))
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        .help(account.seatTier.map { "Seat tier: \($0)" } ?? "")
    }

    private func totals(_ t: UsageTotals) -> some View {
        HStack(spacing: 10) {
            StatCard(label: "Requests", value: model.formatter.string(t.requests))
            // Cost sits right after Requests so it reads before the
            // token breakdown rather than trailing it.
            if t.costUSD != 0 {
                StatCard(label: "Cost", value: model.formatter.currency(t.costUSD))
            }
            StatCard(label: "Input tokens", value: model.formatter.string(t.inputTokens))
            StatCard(label: "Output tokens", value: model.formatter.string(t.outputTokens))
            StatCard(label: "Cached tokens", value: model.formatter.string(t.cachedTokens))
            if t.cacheWriteTokens != 0 {
                StatCard(label: "Cache write tokens",
                         value: model.formatter.string(t.cacheWriteTokens))
            }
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

    /// Approximate table row height for the current font preset, used to
    /// size the (short) Top Models table exactly to its rows so it shows
    /// no empty filler rows.
    private var rowHeight: CGFloat {
        switch model.fontSize {
        case .standard: return 28
        case .large:    return 34
        case .xLarge:   return 42
        case .xxLarge:  return 52
        }
    }

    /// Cache-write and cost columns only exist for sources that report
    /// them (today, KIX) — hide them elsewhere rather than showing zeros.
    private func showsCacheWrites(_ snap: SourceSnapshot) -> Bool {
        snap.totals.cacheWriteTokens != 0
    }

    private func showsCost(_ snap: SourceSnapshot) -> Bool {
        snap.totals.costUSD != 0
    }

    private func topModels(_ snap: SourceSnapshot) -> some View {
        let rows = snap.byModel.filter(\.hasUsage)
            .prefix(10).sorted(using: topSort)
        // header + one row per model + a little breathing room.
        let height = rowHeight * CGFloat(max(rows.count, 1) + 1) + 12
        return Table(rows, sortOrder: $topSort) {
            TableColumn("Model", value: \.model) { Text($0.model).scaledFont(.body) }
                .width(min: w("Model", rows.map(\.model)))
            TableColumn("Requests", value: \.requests) { num($0.requests) }
                .width(min: w("Requests", rows.map { fmt($0.requests) }))
            // Cost leads the numeric columns — it's the headline figure,
            // not a footnote after the token breakdown.
            TableColumn("Cost", value: \.costUSD) { money($0.costUSD) }
                .width(min: w("Cost", rows.map { cash($0.costUSD) }))
                .defaultVisibility(showsCost(snap) ? .visible : .hidden)
            TableColumn("Input", value: \.inputTokens) { num($0.inputTokens) }
                .width(min: w("Input", rows.map { fmt($0.inputTokens) }))
            TableColumn("Output", value: \.outputTokens) { num($0.outputTokens) }
                .width(min: w("Output", rows.map { fmt($0.outputTokens) }))
            TableColumn("Cached", value: \.cachedTokens) { num($0.cachedTokens) }
                .width(min: w("Cached", rows.map { fmt($0.cachedTokens) }))
            // Cache writes / cost are KIX-only; a conditional `if` here
            // confuses Table's generic inference, so the columns always
            // exist and are hidden when the source doesn't report them.
            TableColumn("Cache write", value: \.cacheWriteTokens) {
                num($0.cacheWriteTokens)
            }
            .width(min: w("Cache write", rows.map { fmt($0.cacheWriteTokens) }))
            .defaultVisibility(showsCacheWrites(snap) ? .visible : .hidden)
            TableColumn("Reasoning", value: \.reasoningTokens) { num($0.reasoningTokens) }
                .width(min: w("Reasoning", rows.map { fmt($0.reasoningTokens) }))
        }
        .frame(height: height)
    }

    private func series(_ snap: SourceSnapshot) -> some View {
        let rows = snap.series.filter(\.hasUsage).sorted(using: seriesSort)
        return Table(rows, sortOrder: $seriesSort) {
            TableColumn("Date", value: \.date) { Text($0.date).scaledFont(.body) }
                .width(min: w("Date", rows.map(\.date)))
            TableColumn("Model", value: \.model) { Text($0.model).scaledFont(.body) }
                .width(min: w("Model", rows.map(\.model)))
            TableColumn("Requests", value: \.requests) { num($0.requests) }
                .width(min: w("Requests", rows.map { fmt($0.requests) }))
            // Cost leads the numeric columns — it's the headline figure,
            // not a footnote after the token breakdown.
            TableColumn("Cost", value: \.costUSD) { money($0.costUSD) }
                .width(min: w("Cost", rows.map { cash($0.costUSD) }))
                .defaultVisibility(showsCost(snap) ? .visible : .hidden)
            TableColumn("Input", value: \.inputTokens) { num($0.inputTokens) }
                .width(min: w("Input", rows.map { fmt($0.inputTokens) }))
            TableColumn("Output", value: \.outputTokens) { num($0.outputTokens) }
                .width(min: w("Output", rows.map { fmt($0.outputTokens) }))
            TableColumn("Cached", value: \.cachedTokens) { num($0.cachedTokens) }
                .width(min: w("Cached", rows.map { fmt($0.cachedTokens) }))
            // Cache writes / cost are KIX-only; a conditional `if` here
            // confuses Table's generic inference, so the columns always
            // exist and are hidden when the source doesn't report them.
            TableColumn("Cache write", value: \.cacheWriteTokens) {
                num($0.cacheWriteTokens)
            }
            .width(min: w("Cache write", rows.map { fmt($0.cacheWriteTokens) }))
            .defaultVisibility(showsCacheWrites(snap) ? .visible : .hidden)
            TableColumn("Reasoning", value: \.reasoningTokens) { num($0.reasoningTokens) }
                .width(min: w("Reasoning", rows.map { fmt($0.reasoningTokens) }))
        }
    }

    private func fmt(_ value: Int) -> String { model.formatter.string(value) }

    private func cash(_ value: Double) -> String { model.formatter.currency(value) }

    private func num(_ value: Int) -> some View {
        Text(fmt(value)).scaledFont(.body).monospacedDigit()
    }

    private func money(_ value: Double) -> some View {
        Text(cash(value)).scaledFont(.body).monospacedDigit()
    }

    private func w(_ header: String, _ contents: [String]) -> CGFloat {
        tableColumnWidth(header: header, contents: contents,
                         scale: model.fontSize.sizeScale)
    }
}
