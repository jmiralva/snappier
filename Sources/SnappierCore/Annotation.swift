import CoreGraphics
import Foundation

/// The six annotation colors, on keys `1`–`6`. Kept separate from the accent color.
public enum AnnotationColor: String, Codable, CaseIterable, Sendable {
    case red, orange, yellow, green, blue, black

    /// sRGB components, 0–1.
    public var rgb: (red: CGFloat, green: CGFloat, blue: CGFloat) {
        switch self {
        case .red: (0.96, 0.22, 0.20)
        case .orange: (1.00, 0.58, 0.00)
        case .yellow: (1.00, 0.84, 0.04)
        case .green: (0.20, 0.78, 0.35)
        case .blue: (0.04, 0.52, 1.00)
        case .black: (0.0, 0.0, 0.0)
        }
    }

    public var displayName: String { rawValue.capitalized }

    public func cgColor(alpha: CGFloat = 1) -> CGColor {
        let c = rgb
        return CGColor(srgbRed: c.red, green: c.green, blue: c.blue, alpha: alpha)
    }

    /// The thin outline drawn around text: white for dark colors, black for light ones.
    public var contrastingOutline: CGColor {
        let c = rgb
        let luminance = 0.2126 * c.red + 0.7152 * c.green + 0.0722 * c.blue
        return luminance > 0.6
            ? CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.85)
            : CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.9)
    }
}

/// The three stroke widths, on `[` and `]`. Text size follows the same setting.
public enum StrokeWidth: Int, Codable, CaseIterable, Sendable {
    case thin = 0, medium = 1, thick = 2

    /// Line width in points; multiply by the Screenshot's scale for pixels.
    public var points: CGFloat {
        switch self {
        case .thin: 2
        case .medium: 4
        case .thick: 8
        }
    }

    /// Text size in points.
    public var textPoints: CGFloat {
        switch self {
        case .thin: 16
        case .medium: 24
        case .thick: 36
        }
    }

    /// Marker radius in points.
    public var markerRadiusPoints: CGFloat {
        switch self {
        case .thin: 11
        case .medium: 15
        case .thick: 21
        }
    }

    public var thinner: StrokeWidth { StrokeWidth(rawValue: max(rawValue - 1, 0)) ?? self }
    public var thicker: StrokeWidth { StrokeWidth(rawValue: min(rawValue + 1, 2)) ?? self }
}

/// A single mark on a Screenshot. Geometry is in image pixels, top-left origin,
/// so Annotations stay put whatever size the Editor window is.
public struct Annotation: Codable, Equatable, Identifiable, Sendable {
    public enum Shape: Codable, Equatable, Sendable {
        case rectangle(CGRect)
        case arrow(from: CGPoint, to: CGPoint)
        case pen([CGPoint])
        /// `origin` is the top-left of the first line.
        case text(origin: CGPoint, string: String)
        /// A translucent marker-pen rectangle.
        case highlight(CGRect)
        /// A numbered circle; its number comes from its order among Markers.
        case marker(center: CGPoint)
        /// Pixelates the Original under it.
        case blur(CGRect)
    }

    public var id: UUID
    public var shape: Shape
    public var color: AnnotationColor
    public var width: StrokeWidth
    /// How much bigger or smaller than its stroke width's size a text or
    /// Marker was resized to. nil means 1. Picking a new width resets it.
    public var sizeScale: CGFloat?

    public init(id: UUID = UUID(), shape: Shape, color: AnnotationColor, width: StrokeWidth) {
        self.id = id
        self.shape = shape
        self.color = color
        self.width = width
    }

    /// This Annotation moved by `delta` pixels.
    public func offset(by delta: CGVector) -> Annotation {
        var copy = self
        func move(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x + delta.dx, y: p.y + delta.dy) }
        switch shape {
        case .rectangle(let rect):
            copy.shape = .rectangle(rect.offsetBy(dx: delta.dx, dy: delta.dy))
        case .arrow(let from, let to):
            copy.shape = .arrow(from: move(from), to: move(to))
        case .pen(let points):
            copy.shape = .pen(points.map(move))
        case .text(let origin, let string):
            copy.shape = .text(origin: move(origin), string: string)
        case .highlight(let rect):
            copy.shape = .highlight(rect.offsetBy(dx: delta.dx, dy: delta.dy))
        case .marker(let center):
            copy.shape = .marker(center: move(center))
        case .blur(let rect):
            copy.shape = .blur(rect.offsetBy(dx: delta.dx, dy: delta.dy))
        }
        return copy
    }

    /// The font size of a text Annotation, in image pixels.
    public func textSize(scale: CGFloat) -> CGFloat { width.textPoints * scale * (sizeScale ?? 1) }

    /// The radius of a Marker, in image pixels.
    public func markerRadius(scale: CGFloat) -> CGFloat { width.markerRadiusPoints * scale * (sizeScale ?? 1) }

    public var isMarker: Bool {
        if case .marker = shape { return true }
        return false
    }

    /// The rectangle of a rectangle, highlight, or Blur.
    public var rect: CGRect? {
        switch shape {
        case .rectangle(let r), .highlight(let r), .blur(let r): r
        default: nil
        }
    }

    /// The same kind of rectangle shape with a new rectangle. No-op for other shapes.
    public func withRect(_ r: CGRect) -> Annotation {
        var copy = self
        switch shape {
        case .rectangle: copy.shape = .rectangle(r)
        case .highlight: copy.shape = .highlight(r)
        case .blur: copy.shape = .blur(r)
        default: break
        }
        return copy
    }

    /// True if the Annotation draws nothing worth keeping (a click without a drag).
    public var isDegenerate: Bool {
        switch shape {
        case .rectangle(let rect), .highlight(let rect), .blur(let rect):
            rect.width < 2 || rect.height < 2
        case .marker:
            false
        case .arrow(let from, let to):
            hypot(to.x - from.x, to.y - from.y) < 4
        case .pen(let points):
            points.count < 2
        case .text(_, let string):
            string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
}

extension CGRect {
    /// The rectangle spanned by two corner points, in any order.
    public init(corner a: CGPoint, corner b: CGPoint) {
        self.init(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }
}
