import CoreGraphics
import Foundation

/// Bounds, hit-testing, and resize handles for Annotations, in image pixels.
extension CGFloat {
    func rounded(toPlaces places: Int) -> CGFloat {
        let factor = CGFloat(pow(10.0, Double(places)))
        return (self * factor).rounded() / factor
    }
}

public enum AnnotationGeometry {
    /// The area an Annotation covers, including its stroke.
    public static func bounds(of annotation: Annotation, scale: CGFloat) -> CGRect {
        let half = annotation.width.points * scale / 2
        switch annotation.shape {
        case .rectangle(let rect):
            return rect.insetBy(dx: -half, dy: -half)
        case .arrow(let from, let to):
            let head = AnnotationRenderer.arrowHead(from: from, to: to, lineWidth: half * 2)
            return boundingBox([from, to, head.left, head.right]).insetBy(dx: -half, dy: -half)
        case .pen(let points):
            return boundingBox(points).insetBy(dx: -half, dy: -half)
        case .text(let origin, let string):
            return AnnotationRenderer.textBounds(string, at: origin, size: annotation.textSize(scale: scale))
        case .highlight(let rect), .blur(let rect):
            return rect.standardized
        case .marker(let center):
            let r = annotation.markerRadius(scale: scale)
            return CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
        }
    }

    static func boundingBox(_ points: [CGPoint]) -> CGRect {
        guard let first = points.first else { return .null }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for p in points.dropFirst() {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// True if `point` is on the Annotation, within `tolerance` pixels of its
    /// stroke. Rectangles are hit on their outline only, so you can still
    /// click through to what's inside; text is hit anywhere in its box.
    public static func hitTest(_ annotation: Annotation, at point: CGPoint, tolerance: CGFloat, scale: CGFloat) -> Bool {
        let reach = annotation.width.points * scale / 2 + tolerance
        switch annotation.shape {
        case .rectangle(let rect):
            let outer = rect.insetBy(dx: -reach, dy: -reach)
            let inner = rect.insetBy(dx: reach, dy: reach)
            return outer.contains(point) && (inner.isNull || inner.isEmpty || !inner.contains(point))
        case .arrow(let from, let to):
            if distance(from: point, toSegment: from, to) <= reach { return true }
            let head = AnnotationRenderer.arrowHead(from: from, to: to, lineWidth: annotation.width.points * scale)
            return boundingBox([head.tip, head.left, head.right]).insetBy(dx: -tolerance, dy: -tolerance).contains(point)
        case .pen(let points):
            if points.count == 1 { return hypot(point.x - points[0].x, point.y - points[0].y) <= reach }
            for (a, b) in zip(points, points.dropFirst()) where distance(from: point, toSegment: a, b) <= reach {
                return true
            }
            return false
        case .text, .highlight, .blur:
            return bounds(of: annotation, scale: scale).insetBy(dx: -tolerance, dy: -tolerance).contains(point)
        case .marker(let center):
            return hypot(point.x - center.x, point.y - center.y) <= annotation.markerRadius(scale: scale) + tolerance
        }
    }

    /// For Shift-drawing: `end` moved onto the nearest horizontal, vertical,
    /// or 45-degree line through `start`, as far along it as the drag went.
    public static func snappedToAngle(from start: CGPoint, to end: CGPoint) -> CGPoint {
        let dx = end.x - start.x, dy = end.y - start.y
        guard dx != 0 || dy != 0 else { return end }
        let step = CGFloat.pi / 4
        let angle = (atan2(dy, dx) / step).rounded() * step
        let direction = CGVector(dx: cos(angle), dy: sin(angle))
        let along = dx * direction.dx + dy * direction.dy
        // Round away floating-point noise so a horizontal line is exactly flat.
        return CGPoint(x: (start.x + direction.dx * along).rounded(toPlaces: 3),
                       y: (start.y + direction.dy * along).rounded(toPlaces: 3))
    }

    /// For Shift-drawing: the corner that makes the rectangle from `start`
    /// a square, sized by the longer side of the drag.
    public static func squareCorner(from start: CGPoint, to end: CGPoint) -> CGPoint {
        let dx = end.x - start.x, dy = end.y - start.y
        let side = max(abs(dx), abs(dy))
        return CGPoint(x: start.x + (dx < 0 ? -side : side), y: start.y + (dy < 0 ? -side : side))
    }

    /// True if `point` is within `reach` of the outline of `rect`.
    public static func isNearEdge(of rect: CGRect, point: CGPoint, reach: CGFloat) -> Bool {
        let r = rect.standardized
        let outer = r.insetBy(dx: -reach, dy: -reach)
        let inner = r.insetBy(dx: reach, dy: reach)
        return outer.contains(point) && (inner.isNull || inner.isEmpty || !inner.contains(point))
    }

    /// The topmost Annotation under `point`, if any.
    public static func topmost(in annotations: [Annotation], at point: CGPoint, tolerance: CGFloat, scale: CGFloat) -> Annotation? {
        annotations.last { hitTest($0, at: point, tolerance: tolerance, scale: scale) }
    }

    public static func distance(from p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }

    // MARK: Handles

    /// A draggable point on a selected Annotation.
    public enum Handle: Equatable, Sendable {
        case topLeft, topRight, bottomLeft, bottomRight
        case arrowStart, arrowEnd
    }

    /// The handles an Annotation offers and where they sit. Rectangles,
    /// highlights, and Blurs resize from their corners and arrows from their
    /// ends. Pen strokes, text, and Markers resize from the corners of their
    /// bounds.
    public static func handles(of annotation: Annotation, scale: CGFloat) -> [(Handle, CGPoint)] {
        switch annotation.shape {
        case .rectangle(let r), .highlight(let r), .blur(let r):
            corners(of: r)
        case .arrow(let from, let to):
            [(.arrowStart, from), (.arrowEnd, to)]
        case .pen, .text, .marker:
            corners(of: bounds(of: annotation, scale: scale))
        }
    }

    static func corners(of r: CGRect) -> [(Handle, CGPoint)] {
        [Handle.topLeft, .topRight, .bottomLeft, .bottomRight].map { ($0, corner($0, of: r)) }
    }

    /// Where a corner handle sits on `r`. Arrow handles sit at the origin.
    static func corner(_ handle: Handle, of r: CGRect) -> CGPoint {
        switch handle {
        case .topLeft: CGPoint(x: r.minX, y: r.minY)
        case .topRight: CGPoint(x: r.maxX, y: r.minY)
        case .bottomLeft: CGPoint(x: r.minX, y: r.maxY)
        case .bottomRight: CGPoint(x: r.maxX, y: r.maxY)
        case .arrowStart, .arrowEnd: r.origin
        }
    }

    static func opposite(_ handle: Handle) -> Handle {
        switch handle {
        case .topLeft: .bottomRight
        case .topRight: .bottomLeft
        case .bottomLeft: .topRight
        case .bottomRight: .topLeft
        case .arrowStart: .arrowEnd
        case .arrowEnd: .arrowStart
        }
    }

    /// The handle within `tolerance` of `point`, if any.
    public static func handle(of annotation: Annotation, at point: CGPoint, tolerance: CGFloat, scale: CGFloat) -> Handle? {
        handles(of: annotation, scale: scale).first { hypot($0.1.x - point.x, $0.1.y - point.y) <= tolerance }?.0
    }

    /// The smallest a resized pen stroke gets, in pixels, and the range a
    /// text or Marker can be scaled to.
    static let minimumStrokeExtent: CGFloat = 8
    static let sizeScaleRange: ClosedRange<CGFloat> = 0.25...8

    /// `rect` with one corner moved to `point`, the opposite corner fixed.
    public static func movingCorner(_ handle: Handle, of r: CGRect, to point: CGPoint) -> CGRect {
        switch handle {
        case .topLeft: CGRect(corner: point, corner: CGPoint(x: r.maxX, y: r.maxY))
        case .topRight: CGRect(corner: point, corner: CGPoint(x: r.minX, y: r.maxY))
        case .bottomLeft: CGRect(corner: point, corner: CGPoint(x: r.maxX, y: r.minY))
        case .bottomRight: CGRect(corner: point, corner: CGPoint(x: r.minX, y: r.minY))
        case .arrowStart, .arrowEnd: r
        }
    }

    /// `annotation` with `handle` moved to `point`. A corner drag keeps the
    /// opposite corner fixed. Rectangles and pen strokes stretch and may flip
    /// past it; text and Markers scale evenly.
    public static func moving(_ handle: Handle, of annotation: Annotation, to point: CGPoint, scale: CGFloat) -> Annotation {
        var copy = annotation
        if let r = annotation.rect {
            return annotation.withRect(movingCorner(handle, of: r, to: point))
        }
        switch (annotation.shape, handle) {
        case (.arrow(_, let to), .arrowStart):
            copy.shape = .arrow(from: point, to: to)
        case (.arrow(let from, _), .arrowEnd):
            copy.shape = .arrow(from: from, to: point)
        case (.pen(let points), .topLeft), (.pen(let points), .topRight),
             (.pen(let points), .bottomLeft), (.pen(let points), .bottomRight):
            // Stretch the stroke about the opposite corner. Dragging past it
            // mirrors the stroke, like a rectangle flips.
            let box = bounds(of: annotation, scale: scale)
            let anchor = corner(opposite(handle), of: box)
            let dragged = corner(handle, of: box)
            func factor(_ to: CGFloat, _ from: CGFloat, _ extent: CGFloat) -> CGFloat {
                guard abs(from) > 0.001 else { return 1 }
                var f = to / from
                if abs(f * extent) < minimumStrokeExtent { f = (f < 0 ? -1 : 1) * minimumStrokeExtent / extent }
                return f
            }
            let sx = factor(point.x - anchor.x, dragged.x - anchor.x, box.width)
            let sy = factor(point.y - anchor.y, dragged.y - anchor.y, box.height)
            copy.shape = .pen(points.map {
                CGPoint(x: anchor.x + ($0.x - anchor.x) * sx, y: anchor.y + ($0.y - anchor.y) * sy)
            })
        case (.text, _), (.marker, _):
            // Scale evenly about the opposite corner, by how far along the
            // diagonal the handle was dragged.
            guard handle != .arrowStart, handle != .arrowEnd else { break }
            let box = bounds(of: annotation, scale: scale)
            let anchor = corner(opposite(handle), of: box)
            let dragged = corner(handle, of: box)
            let diagonal = CGVector(dx: dragged.x - anchor.x, dy: dragged.y - anchor.y)
            let lengthSquared = diagonal.dx * diagonal.dx + diagonal.dy * diagonal.dy
            guard lengthSquared > 0 else { break }
            let along = ((point.x - anchor.x) * diagonal.dx + (point.y - anchor.y) * diagonal.dy) / lengthSquared
            let current = annotation.sizeScale ?? 1
            let next = min(max(current * along, sizeScaleRange.lowerBound), sizeScaleRange.upperBound)
            copy.sizeScale = abs(next - 1) < 0.001 ? nil : next
            // Keep the opposite corner where it was.
            let resized = corner(opposite(handle), of: bounds(of: copy, scale: scale))
            copy = copy.offset(by: CGVector(dx: anchor.x - resized.x, dy: anchor.y - resized.y))
        default:
            break
        }
        return copy
    }
}
