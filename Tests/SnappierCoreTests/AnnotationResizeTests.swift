import CoreGraphics
import Foundation
import Testing
@testable import SnappierCore

private func close(_ a: CGFloat, _ b: CGFloat, within tolerance: CGFloat = 0.01) -> Bool { abs(a - b) <= tolerance }

@Test func everyKindOfAnnotationHasResizeHandles() {
    let shapes: [Annotation.Shape] = [
        .rectangle(CGRect(x: 0, y: 0, width: 40, height: 30)),
        .highlight(CGRect(x: 0, y: 0, width: 40, height: 30)),
        .blur(CGRect(x: 0, y: 0, width: 40, height: 30)),
        .arrow(from: .zero, to: CGPoint(x: 50, y: 50)),
        .pen([.zero, CGPoint(x: 30, y: 20), CGPoint(x: 60, y: 0)]),
        .text(origin: CGPoint(x: 10, y: 10), string: "Hello"),
        .marker(center: CGPoint(x: 50, y: 50)),
    ]
    for shape in shapes {
        let annotation = Annotation(shape: shape, color: .red, width: .medium)
        #expect(!AnnotationGeometry.handles(of: annotation, scale: 2).isEmpty, "\(shape)")
    }
}

@Test func penStretchesAboutTheOppositeCorner() {
    let pen = Annotation(shape: .pen([CGPoint(x: 10, y: 10), CGPoint(x: 50, y: 30)]), color: .blue, width: .thin)
    let box = AnnotationGeometry.bounds(of: pen, scale: 1)
    let anchor = CGPoint(x: box.minX, y: box.minY)
    // Drag the bottom-right corner so the box doubles in both directions.
    let target = CGPoint(x: anchor.x + box.width * 2, y: anchor.y + box.height * 2)
    let resized = AnnotationGeometry.moving(.bottomRight, of: pen, to: target, scale: 1)
    guard case .pen(let points) = resized.shape else { Issue.record("not a pen"); return }
    #expect(close(points[0].x, anchor.x + (10 - anchor.x) * 2))
    #expect(close(points[1].y, anchor.y + (30 - anchor.y) * 2))
}

@Test func penNeverCollapsesToNothing() {
    let pen = Annotation(shape: .pen([CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 100)]), color: .blue, width: .thin)
    let box = AnnotationGeometry.bounds(of: pen, scale: 1)
    let resized = AnnotationGeometry.moving(.bottomRight, of: pen, to: CGPoint(x: box.minX, y: box.minY), scale: 1)
    guard case .pen(let points) = resized.shape else { Issue.record("not a pen"); return }
    #expect(abs(points[1].x - points[0].x) >= 4)
    #expect(abs(points[1].y - points[0].y) >= 4)
}

@Test func markerScalesEvenlyAndKeepsTheOppositeCorner() {
    let marker = Annotation(shape: .marker(center: CGPoint(x: 100, y: 100)), color: .red, width: .medium)
    let box = AnnotationGeometry.bounds(of: marker, scale: 1)
    let target = CGPoint(x: box.minX + box.width * 2, y: box.minY + box.height * 2)
    let resized = AnnotationGeometry.moving(.bottomRight, of: marker, to: target, scale: 1)
    #expect(close(resized.sizeScale ?? 1, 2))
    let newBox = AnnotationGeometry.bounds(of: resized, scale: 1)
    #expect(close(newBox.minX, box.minX))
    #expect(close(newBox.minY, box.minY))
    #expect(close(newBox.width, box.width * 2))
}

@Test func textScalesFromTheTopLeftHandle() {
    let text = Annotation(shape: .text(origin: CGPoint(x: 200, y: 200), string: "Note"), color: .black, width: .medium)
    let box = AnnotationGeometry.bounds(of: text, scale: 2)
    // Drag the top-left corner halfway towards the bottom-right one.
    let target = CGPoint(x: box.minX + box.width / 2, y: box.minY + box.height / 2)
    let resized = AnnotationGeometry.moving(.topLeft, of: text, to: target, scale: 2)
    #expect(close(resized.sizeScale ?? 1, 0.5))
    #expect(close(resized.textSize(scale: 2), text.textSize(scale: 2) / 2))
    let newBox = AnnotationGeometry.bounds(of: resized, scale: 2)
    #expect(close(newBox.maxX, box.maxX, within: 0.5))
    #expect(close(newBox.maxY, box.maxY, within: 0.5))
}

@Test func sizeScaleIsClamped() {
    let marker = Annotation(shape: .marker(center: CGPoint(x: 100, y: 100)), color: .red, width: .medium)
    let box = AnnotationGeometry.bounds(of: marker, scale: 1)
    let tiny = AnnotationGeometry.moving(.bottomRight, of: marker, to: CGPoint(x: box.minX, y: box.minY), scale: 1)
    #expect(tiny.sizeScale == 0.25)
}

@Test func annotationsSavedBeforeResizingStillDecode() throws {
    let marker = Annotation(shape: .marker(center: CGPoint(x: 1, y: 2)), color: .red, width: .thin)
    let data = try JSONEncoder().encode(marker)
    #expect(!String(decoding: data, as: UTF8.self).contains("sizeScale"))
    #expect(try JSONDecoder().decode(Annotation.self, from: data) == marker)
    var bigger = marker
    bigger.sizeScale = 1.5
    #expect(try JSONDecoder().decode(Annotation.self, from: JSONEncoder().encode(bigger)) == bigger)
}
