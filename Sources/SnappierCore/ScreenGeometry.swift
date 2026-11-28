import CoreGraphics

/// Coordinate conversions between CoreGraphics and AppKit global spaces,
/// and display lookup for the Selection overlay.
public enum ScreenGeometry {
    /// Converts a CoreGraphics global rect (top-left origin of the primary display, y down)
    /// to AppKit global coordinates (bottom-left origin of the primary display, y up).
    public static func appKitRect(fromCG rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Index of the frame containing `point`, using `NSMouseInRect` non-flipped semantics
    /// (x in `[minX, maxX)`, y in `(minY, maxY]`) so a shared edge belongs to exactly one display.
    /// Falls back to the nearest frame (first wins on ties). Nil only when `frames` is empty.
    public static func screenIndex(containing point: CGPoint, frames: [CGRect]) -> Int? {
        if let hit = frames.firstIndex(where: {
            point.x >= $0.minX && point.x < $0.maxX && point.y > $0.minY && point.y <= $0.maxY
        }) {
            return hit
        }
        var best: (index: Int, distance: CGFloat)?
        for (index, frame) in frames.enumerated() {
            let dx = max(frame.minX - point.x, 0, point.x - frame.maxX)
            let dy = max(frame.minY - point.y, 0, point.y - frame.maxY)
            let distance = (dx * dx + dy * dy).squareRoot()
            if best == nil || distance < best!.distance {
                best = (index, distance)
            }
        }
        return best?.index
    }
}
