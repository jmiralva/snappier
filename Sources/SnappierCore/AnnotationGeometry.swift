import CoreGraphics
import Foundation

/// Bounds, hit-testing, and resize handles for Annotations, in image pixels.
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
            return AnnotationRenderer.textBounds(string, at: origin, size: annotation.width.textPoints * scale)
        case .highlight(let rect), .blur(let rect):
            return rect.standardized
        case .marker(let center):
            let r = annotation.width.markerRadiusPoints * scale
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
            return hypot(point.x - center.x, point.y - center.y) <= annotation.width.markerRadiusPoints * scale + tolerance
        }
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

    /// The handles an Annotation offers and where they sit. Pen strokes and
    /// text only move.
    public static func handles(of annotation: Annotation) -> [(Handle, CGPoint)] {
        switch annotation.shape {
        case .rectangle(let r), .highlight(let r), .blur(let r):
            [(.topLeft, CGPoint(x: r.minX, y: r.minY)), (.topRight, CGPoint(x: r.maxX, y: r.minY)),
             (.bottomLeft, CGPoint(x: r.minX, y: r.maxY)), (.bottomRight, CGPoint(x: r.maxX, y: r.maxY))]
        case .arrow(let from, let to):
            [(.arrowStart, from), (.arrowEnd, to)]
        case .pen, .text, .marker:
            []
        }
    }

    /// The handle within `tolerance` of `point`, if any.
    public static func handle(of annotation: Annotation, at point: CGPoint, tolerance: CGFloat) -> Handle? {
        handles(of: annotation).first { hypot($0.1.x - point.x, $0.1.y - point.y) <= tolerance }?.0
    }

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

    /// `annotation` with `handle` moved to `point`. A rectangle corner drag
    /// keeps the opposite corner fixed, and may flip past it.
    public static func moving(_ handle: Handle, of annotation: Annotation, to point: CGPoint) -> Annotation {
        var copy = annotation
        if let r = annotation.rect {
            return annotation.withRect(movingCorner(handle, of: r, to: point))
        }
        switch (annotation.shape, handle) {
        case (.arrow(_, let to), .arrowStart):
            copy.shape = .arrow(from: point, to: to)
        case (.arrow(let from, _), .arrowEnd):
            copy.shape = .arrow(from: from, to: point)
        default:
            break
        }
        return copy
    }
}
