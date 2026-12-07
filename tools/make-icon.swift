#!/usr/bin/env swift
// Draws the ModelsUsage app icon and writes tools/AppIcon.icns.
//
//   swift tools/make-icon.swift            # from the repo root
//
// The artwork is code so it can be tweaked and regenerated without an
// image editor: a macOS-style rounded square with a blue→teal gradient,
// three rising usage bars, and a quota gauge arc. The generated .icns is
// committed; tools/build-app.sh copies it into the bundle.

import AppKit

let toolsDir = URL(fileURLWithPath: CommandLine.arguments[0])
    .deletingLastPathComponent()
let iconset = FileManager.default.temporaryDirectory
    .appendingPathComponent("AppIcon-\(UUID().uuidString).iconset")
let output = toolsDir.appendingPathComponent("AppIcon.icns")

/// Render the icon at `px` × `px` pixels.
func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext

    // Work in a 1024-point canvas regardless of output size.
    let s = CGFloat(px) / 1024
    ctx.scaleBy(x: s, y: s)

    // Apple's icon grid: 824×824 body centred in 1024, corner radius ~185,
    // leaving room for the drop shadow.
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28,
                  color: NSColor.black.withAlphaComponent(0.35).cgColor)
    ctx.addPath(shape)
    ctx.setFillColor(NSColor.black.cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()
    let gradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [
            NSColor(srgbRed: 0.12, green: 0.27, blue: 0.62, alpha: 1).cgColor,
            NSColor(srgbRed: 0.10, green: 0.62, blue: 0.70, alpha: 1).cgColor,
        ] as CFArray,
        locations: [0, 1])!
    ctx.drawLinearGradient(
        gradient, start: CGPoint(x: 100, y: 100), end: CGPoint(x: 924, y: 924),
        options: [])

    // Quota gauge: a faint full track and a bright arc ~70% of the way.
    let centre = CGPoint(x: 512, y: 356)
    let radius: CGFloat = 330
    let start = CGFloat.pi * 0.95, end = CGFloat.pi * 0.05
    ctx.setLineCap(.round)
    ctx.setLineWidth(46)
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.22).cgColor)
    ctx.addArc(center: centre, radius: radius, startAngle: start, endAngle: end, clockwise: true)
    ctx.strokePath()
    let filled = start - (start - end) * 0.7
    ctx.setStrokeColor(NSColor(srgbRed: 1, green: 0.84, blue: 0.35, alpha: 1).cgColor)
    ctx.addArc(center: centre, radius: radius, startAngle: start, endAngle: filled, clockwise: true)
    ctx.strokePath()

    // Three rising usage bars inside the gauge.
    ctx.setFillColor(NSColor.white.cgColor)
    let barWidth: CGFloat = 96, gap: CGFloat = 44, baseY: CGFloat = 316
    let heights: [CGFloat] = [110, 180, 260]
    let totalWidth = barWidth * 3 + gap * 2
    for (i, h) in heights.enumerated() {
        let x = 512 - totalWidth / 2 + CGFloat(i) * (barWidth + gap)
        let bar = CGRect(x: x, y: baseY, width: barWidth, height: h)
        ctx.addPath(CGPath(roundedRect: bar, cornerWidth: 26, cornerHeight: 26, transform: nil))
        ctx.fillPath()
    }
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }

// The sizes iconutil expects: 16…512 pt at 1× and 2×.
for pt in [16, 32, 128, 256, 512] {
    try render(pt).write(to: iconset.appendingPathComponent("icon_\(pt)x\(pt).png"))
    try render(pt * 2).write(to: iconset.appendingPathComponent("icon_\(pt)x\(pt)@2x.png"))
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
    FileHandle.standardError.write("iconutil failed\n".data(using: .utf8)!)
    exit(1)
}
print("Wrote \(output.path)")
