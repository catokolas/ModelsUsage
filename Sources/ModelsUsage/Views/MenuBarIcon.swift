import AppKit

/// The menu-bar glyph: the app icon's three rising bars under a quota
/// gauge arc, redrawn at menu-bar size (see tools/make-icon.swift).
///
/// It's a template image, so macOS tints it for light/dark menu bars and
/// the highlighted state. Templates honour alpha, which keeps the
/// two-tone gauge: a faint full track with a solid ~70% fill.
enum MenuBarIcon {
    static let image: NSImage = {
        let image = NSImage(size: NSSize(width: 20, height: 16), flipped: false) { _ in
            draw()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Models Usage"
        return image
    }()

    /// Draws in a 20×16 pt canvas, origin bottom-left.
    static func draw() {
        let centre = NSPoint(x: 10, y: 4)
        let radius: CGFloat = 8.5
        // Same sweep as the app icon: from ~171° to ~9°, clockwise.
        let start: CGFloat = 171, end: CGFloat = 9
        let filled = start - (start - end) * 0.7

        func arc(to endAngle: CGFloat, alpha: CGFloat) {
            let path = NSBezierPath()
            path.appendArc(withCenter: centre, radius: radius,
                           startAngle: start, endAngle: endAngle, clockwise: true)
            path.lineWidth = 1.8
            path.lineCapStyle = .round
            NSColor.black.withAlphaComponent(alpha).setStroke()
            path.stroke()
        }
        arc(to: end, alpha: 0.35)
        arc(to: filled, alpha: 1)

        // Three rising bars, kept clear of the arc's inner edge.
        NSColor.black.setFill()
        let barWidth: CGFloat = 2.6, gap: CGFloat = 1.3, baseY: CGFloat = 1.5
        let heights: [CGFloat] = [3.2, 5.2, 7.5]
        let left = centre.x - (barWidth * 3 + gap * 2) / 2
        for (i, h) in heights.enumerated() {
            let rect = NSRect(x: left + CGFloat(i) * (barWidth + gap), y: baseY,
                              width: barWidth, height: h)
            NSBezierPath(roundedRect: rect, xRadius: 0.7, yRadius: 0.7).fill()
        }
    }
}
