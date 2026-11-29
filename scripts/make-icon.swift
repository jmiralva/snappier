// Draws Snappier's app icon (concept C1: a white dashed Selection with a
// crosshair on a violet rounded square) and writes Resources/AppIcon.icns.
//
//     swift scripts/make-icon.swift
//
// The icon is drawn in code so it can be regenerated and reviewed as text.
import AppKit

let violet = NSColor(srgbRed: 124 / 255, green: 92 / 255, blue: 255 / 255, alpha: 1)
let violetDark = NSColor(srgbRed: 92 / 255, green: 62 / 255, blue: 224 / 255, alpha: 1)

/// One icon image `size` pixels square, drawn on the 1024 design grid.
func drawIcon(size: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    rep.size = NSSize(width: size, height: size)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let context = NSGraphicsContext.current!.cgContext
    let k = CGFloat(size) / 1024
    context.scaleBy(x: k, y: k)

    // macOS icon grid: an 824 pt rounded square centered on 1024, with a soft shadow.
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
    shadow.shadowOffset = NSSize(width: 0, height: -12)
    shadow.shadowBlurRadius = 28
    shadow.set()
    violet.setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: violet, ending: violetDark)!.draw(in: shape, angle: -90)

    // The Selection: dashed, with solid corners, and a crosshair on its
    // lower-right corner, like the menu bar glyph.
    let line: CGFloat = 46
    let corner = CGPoint(x: 668, y: 356)
    let side: CGFloat = 380
    NSColor.white.setStroke()
    let selection = NSBezierPath()
    selection.lineWidth = line
    selection.lineCapStyle = .butt
    selection.lineJoinStyle = .miter
    selection.move(to: corner)
    selection.line(to: CGPoint(x: corner.x, y: corner.y + side))
    selection.line(to: CGPoint(x: corner.x - side, y: corner.y + side))
    selection.line(to: CGPoint(x: corner.x - side, y: corner.y))
    selection.close()
    // Three dash periods per side, centered so every corner reads as solid.
    let period = side / 3
    selection.setLineDash([period * 0.58, period * 0.42], count: 2, phase: period * 0.29)
    selection.stroke()

    let arm: CGFloat = 150
    let crosshair = NSBezierPath()
    crosshair.lineWidth = line
    crosshair.lineCapStyle = .round
    crosshair.move(to: CGPoint(x: corner.x - arm, y: corner.y))
    crosshair.line(to: CGPoint(x: corner.x + arm, y: corner.y))
    crosshair.move(to: CGPoint(x: corner.x, y: corner.y - arm))
    crosshair.line(to: CGPoint(x: corner.x, y: corner.y + arm))
    crosshair.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : FileManager.default.currentDirectoryPath)
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    try drawIcon(size: points).write(to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
    try drawIcon(size: points * 2).write(to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}
let output = root.appendingPathComponent("Resources/AppIcon.icns")
let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try process.run()
process.waitUntilExit()
try? FileManager.default.removeItem(at: iconset)
guard process.terminationStatus == 0 else { fatalError("iconutil failed") }
print("Wrote \(output.path)")
