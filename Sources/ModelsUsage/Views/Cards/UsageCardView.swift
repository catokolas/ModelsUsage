import SwiftUI
import ModelsUsageKit

/// A live "current usage window" card for one source.
struct UsageCardView: View {
    let title: String
    let window: UsageWindow
    let formatter: CompactNumberFormatter
    /// When true, the card stretches to fill its container's height (used
    /// for the equal-height row on Summary). Otherwise it hugs its content.
    var fillHeight: Bool = false

    private var fraction: Double? {
        if let pct = window.rateLimitPercent { return min(1, max(0, pct / 100)) }
        return window.fractionUsed
    }

    private var barColor: Color {
        guard let f = fraction else { return .accentColor }
        if f >= 0.9 { return .red }
        if f >= 0.7 { return .yellow }
        return .green
    }

    var body: some View {
        // Self-tick so the reset countdown repaints once a second without
        // republishing the whole model (which would dismiss the menu bar's
        // open submenu).
        TimelineView(.periodic(from: .now, by: 1)) { context in
            card(now: context.date)
        }
    }

    private func card(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(title).scaledFont(.headline)
                if let plan = window.planLabel {
                    Text(plan)
                        .scaledFont(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.tint.opacity(0.15), in: Capsule())
                }
                Spacer()
                Text(window.label)
                    .scaledFont(.caption2)
                    .foregroundStyle(.secondary)
            }

            Text(headline).scaledFont(.title3).monospacedDigit()

            if let f = fraction {
                ProgressView(value: f).tint(barColor)
            }

            Text(detail(now: now))
                .scaledFont(.caption)
                .foregroundStyle(.secondary)

            // Server-side resource limits (KIX), one gauge per period.
            if !window.limits.isEmpty {
                Divider().padding(.vertical, 2)
                ForEach(window.limits) { limit in
                    ResourceLimitView(limit: limit, formatter: formatter, now: now)
                }
            }
        }
        .padding(12)
        // On Summary, fill the cell so sibling cards share one height.
        // Elsewhere, hug content so the card doesn't balloon vertically.
        .frame(maxWidth: .infinity,
               maxHeight: fillHeight ? .infinity : nil,
               alignment: .topLeading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }

    private var headline: String {
        if let pct = window.rateLimitPercent {
            return "\(Int(pct.rounded()))% used"
        }
        if let f = window.fractionUsed {
            return "\(Int((f * 100).rounded()))% used"
        }
        return formatter.string(window.tokensUsed) + " tokens"
    }

    private func detail(now: Date) -> String {
        var parts: [String] = []
        if let q = window.quotaTokens, q > 0 {
            parts.append("\(formatter.string(window.tokensUsed)) / \(formatter.string(q))")
        } else if window.rateLimitPercent != nil {
            parts.append("\(formatter.string(window.tokensUsed)) tokens")
        }
        if let cost = window.costUSD {
            parts.append("≈ \(formatter.currency(cost))")
        }
        if let reset = countdownString(to: window.resetEpoch, from: now) {
            parts.append("resets in \(reset)")
        }
        if let model = window.lastModel {
            parts.append(model)
        }
        return parts.isEmpty ? "idle" : parts.joined(separator: " • ")
    }
}

/// A small totals stat tile (Requests / Input / Output / …).
struct StatCard: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .scaledFont(.caption2)
                .foregroundStyle(.secondary)
            Text(value).scaledFont(.title3).monospacedDigit()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1))
    }
}
