import AppKit

/// Snappier's menu bar mark: a dashed Selection rectangle with a crosshair at
/// its lower-right corner. Drawn in code as a template image, so macOS tints it
/// for light and dark menu bars.
enum MenuBarIcon {
    static func make() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let lineWidth: CGFloat = 1.5
            let side: CGFloat = 10.5
            // Lower-right corner of the Selection, where the crosshair is centered.
            let corner = NSPoint(x: 12.25, y: 5.75)

            NSColor.black.setStroke()

            // Trace the Selection from the crosshair corner, counterclockwise.
            // Each side is three dash periods (2 on, 1.5 off), and the phase
            // centers a dash on every corner so all four corners read as solid.
            let selection = NSBezierPath()
            selection.lineWidth = lineWidth
            selection.move(to: corner)
            selection.line(to: NSPoint(x: corner.x, y: corner.y + side))
            selection.line(to: NSPoint(x: corner.x - side, y: corner.y + side))
            selection.line(to: NSPoint(x: corner.x - side, y: corner.y))
            selection.close()
            selection.setLineDash([2, 1.5], count: 2, phase: 1)
            selection.stroke()

            // The arms end where a dash ends, so they blend into the Selection's edges.
            let arm: CGFloat = 4.5
            let crosshair = NSBezierPath()
            crosshair.lineWidth = lineWidth
            crosshair.move(to: NSPoint(x: corner.x - arm, y: corner.y))
            crosshair.line(to: NSPoint(x: corner.x + arm, y: corner.y))
            crosshair.move(to: NSPoint(x: corner.x, y: corner.y - arm))
            crosshair.line(to: NSPoint(x: corner.x, y: corner.y + arm))
            crosshair.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Snappier"
        return image
    }

    /// While recording: a red disc with a white stop square. Not a template,
    /// so it stays red on any menu bar.
    static func makeRecording() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.systemRed.setFill()
            NSBezierPath(ovalIn: NSRect(x: 1.5, y: 1.5, width: 15, height: 15)).fill()
            NSColor.white.setFill()
            NSBezierPath(roundedRect: NSRect(x: 6, y: 6, width: 6, height: 6), xRadius: 1.2, yRadius: 1.2).fill()
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = "Stop recording"
        return image
    }
}
