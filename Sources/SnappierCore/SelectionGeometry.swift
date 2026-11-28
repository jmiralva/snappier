import CoreGraphics

/// Pure geometry for the drag-to-select Selection.
public enum SelectionGeometry {
    /// Smallest side, in points, a Selection may have to count as a real selection.
    public static let minimumSide: CGFloat = 3

    /// The normalized rect between two points, both clamped into `bounds`.
    public static func rect(from start: CGPoint, to current: CGPoint, within bounds: CGRect) -> CGRect {
        let a = clamp(start, to: bounds)
        let b = clamp(current, to: bounds)
        return CGRect(
            x: min(a.x, b.x), y: min(a.y, b.y),
            width: abs(a.x - b.x), height: abs(a.y - b.y)
        )
    }

    public static func clamp(_ point: CGPoint, to bounds: CGRect) -> CGPoint {
        CGPoint(
            x: min(max(point.x, bounds.minX), bounds.maxX),
            y: min(max(point.y, bounds.minY), bounds.maxY)
        )
    }

    /// Converts a display-local rect in points (bottom-left origin) to image pixels
    /// (top-left origin). Each edge is rounded to the nearest pixel independently.
    public static func pixelRect(forLocal rect: CGRect, displayHeight: CGFloat, scale: CGFloat) -> CGRect {
        let left = (rect.minX * scale).rounded()
        let right = (rect.maxX * scale).rounded()
        let top = ((displayHeight - rect.maxY) * scale).rounded()
        let bottom = ((displayHeight - rect.minY) * scale).rounded()
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    public static func isLargeEnough(_ rect: CGRect) -> Bool {
        rect.width >= minimumSide && rect.height >= minimumSide
    }

    /// Dimension label such as "1280 × 720".
    public static func sizeText(_ pixelRect: CGRect) -> String {
        "\(Int(pixelRect.width.rounded())) \u{00D7} \(Int(pixelRect.height.rounded()))"
    }
}
