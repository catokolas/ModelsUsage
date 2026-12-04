import SwiftUI
import ModelsUsageKit

/// One KIX resource limit as a labelled gauge: period, usage against each
/// configured dimension, and time until the window resets. Embedded in the
/// KIX usage card (own limits) and the KIX tab (other users' limits).
struct ResourceLimitView: View {
    let limit: ResourceLimit
    let formatter: CompactNumberFormatter
    let now: Date
    /// Prefix the period with the owner's username (admin view).
    var showOwner: Bool = false

    private var barColor: Color {
        let f = limit.fractionUsed
        if limit.exceeded || f >= 0.9 { return .red }
        if f >= 0.7 { return .yellow }
        return .green
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(title).scaledFont(.caption, weight: .semibold)
                if limit.exceeded {
                    Text("Limit reached")
                        .scaledFont(.caption2)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(.red, in: Capsule())
                }
                Spacer()
                Text("\(Int((limit.fractionUsed * 100).rounded()))%")
                    .scaledFont(.caption)
                    .monospacedDigit()
            }
            ProgressView(value: limit.fractionUsed).tint(barColor)
            Text(detail)
                .scaledFont(.caption2)
                .foregroundStyle(.secondary)
        }
        // The server computes `exceeded` live; blocking happens in a
        // periodic job, so don't promise requests are rejected yet.
        .help(limit.exceeded
              ? "Usage has reached this limit. KIX starts rejecting requests on its next limit check, until the window resets."
              : "Window \(Self.windowFormatter.string(from: limit.windowStart)) – \(Self.windowFormatter.string(from: limit.windowEnd))")
    }

    private var title: String {
        let period = "Limit per \(limit.period)"
        guard showOwner, let owner = limit.ownerUsername else { return period }
        return "\(owner) · \(period)"
    }

    private var detail: String {
        var parts: [String] = []
        if let used = limit.costUsedUSD, let cap = limit.costLimitUSD {
            parts.append("\(formatter.currency(used)) / \(formatter.currency(cap))")
        }
        if let used = limit.requestsUsed, let cap = limit.requestsLimit {
            parts.append("\(formatter.string(used)) / \(formatter.string(cap)) requests")
        }
        if let reset = countdownString(to: limit.windowEnd, from: now) {
            parts.append("resets in \(reset)")
        }
        return parts.joined(separator: " • ")
    }

    private static let windowFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()
}
