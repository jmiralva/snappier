import CoreGraphics
import Foundation
import Testing
@testable import SnappierCore

private func marker(_ x: CGFloat) -> Annotation {
    Annotation(shape: .marker(center: CGPoint(x: x, y: 10)), color: .red, width: .medium)
}

@Test func markersNumberInOrderAndRenumberOnRemove() {
    let a = marker(10), b = marker(50), c = marker(90)
    let box = Annotation(shape: .rectangle(.init(x: 0, y: 0, width: 5, height: 5)), color: .red, width: .thin)
    var numbers = AnnotationRenderer.markerNumbers([a, box, b, c])
    #expect(numbers[a.id] == 1 && numbers[b.id] == 2 && numbers[c.id] == 3 && numbers[box.id] == nil)
    numbers = AnnotationRenderer.markerNumbers([a, c])
    #expect(numbers[c.id] == 2)
}

@Test func markerIsHitInsideItsCircle() {
    let m = marker(100)
    #expect(AnnotationGeometry.hitTest(m, at: CGPoint(x: 110, y: 15), tolerance: 0, scale: 1))
    #expect(!AnnotationGeometry.hitTest(m, at: CGPoint(x: 140, y: 10), tolerance: 0, scale: 1))
    #expect(!m.isDegenerate)
}

@Test func highlightAndBlurResizeLikeRectangles() {
    let h = Annotation(shape: .highlight(CGRect(x: 10, y: 10, width: 20, height: 20)), color: .yellow, width: .thin)
    let moved = AnnotationGeometry.moving(.topLeft, of: h, to: CGPoint(x: 0, y: 5), scale: 1)
    #expect(moved.shape == .highlight(CGRect(x: 0, y: 5, width: 30, height: 25)))
    #expect(AnnotationGeometry.handles(of: h, scale: 1).count == 4)
    let blur = Annotation(shape: .blur(CGRect(x: 0, y: 0, width: 40, height: 40)), color: .red, width: .thin)
    #expect(AnnotationGeometry.hitTest(blur, at: CGPoint(x: 20, y: 20), tolerance: 0, scale: 1))
}

/// A striped image: alternating black and white columns, 1 px each.
private func stripes(width: Int, height: Int) -> CGImage {
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(gray: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    ctx.setFillColor(CGColor(gray: 0, alpha: 1))
    for x in stride(from: 0, to: width, by: 2) { ctx.fill(CGRect(x: x, y: 0, width: 1, height: height)) }
    return ctx.makeImage()!
}

private func gray(_ image: CGImage, x: Int, y: Int) -> Int {
    var data = [UInt8](repeating: 0, count: 4)
    let ctx = CGContext(data: &data, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
    return Int(data[0])
}

@Test func blurAveragesDetailAway() throws {
    let original = stripes(width: 80, height: 80)
    let blur = Annotation(shape: .blur(CGRect(x: 0, y: 0, width: 40, height: 40)), color: .red, width: .thin)
    let rendered = try #require(AnnotationRenderer.render(original: original, annotations: [blur], scale: 1))
    // Inside: neighbouring columns now share one mid-grey block color.
    let a = gray(rendered, x: 10, y: 10), b = gray(rendered, x: 11, y: 10)
    #expect(a == b && a > 60 && a < 200)
    // Outside: stripes untouched.
    #expect(gray(rendered, x: 60, y: 60) != gray(rendered, x: 61, y: 60))
}

@Test func renderCropsToTheCrop() throws {
    let rendered = try #require(AnnotationRenderer.render(
        original: makeImage(width: 100, height: 50), annotations: [], scale: 2,
        crop: CGRect(x: 10, y: 5, width: 30, height: 20)
    ))
    #expect(rendered.width == 30 && rendered.height == 20)
}

@Test func cropIsNormalizedAndUndoable() {
    let size = CGSize(width: 100, height: 50)
    #expect(EditorDocument.normalizedCrop(CGRect(x: -10, y: -10, width: 50.4, height: 30), imageSize: size) == CGRect(x: 0, y: 0, width: 41, height: 20))
    #expect(EditorDocument.normalizedCrop(CGRect(x: 0, y: 0, width: 100, height: 50), imageSize: size) == nil)
    #expect(EditorDocument.normalizedCrop(CGRect(x: 5, y: 5, width: 2, height: 30), imageSize: size) == nil)
    var doc = EditorDocument()
    doc.setCrop(CGRect(x: 10, y: 10, width: 20, height: 20), imageSize: size)
    #expect(doc.crop == CGRect(x: 10, y: 10, width: 20, height: 20))
    doc.undo()
    #expect(doc.crop == nil)
    doc.redo()
    #expect(doc.crop != nil)
}

@Test func companionFileKeepsCrop() throws {
    let file = CompanionFile(originalPNG: Data([1]), scale: 2, annotations: [marker(5)], crop: CGRect(x: 1, y: 2, width: 3, height: 4))
    #expect(try CompanionFile.decode(file.encoded()) == file)
}

@Test func newToolKeysAreBound() {
    let map = Keymap<EditorAction>.editorDefaults
    #expect(map.action(for: KeyCombo("h")) == .toolHighlighter)
    #expect(map.action(for: KeyCombo("n")) == .toolMarker)
    #expect(map.action(for: KeyCombo("o")) == .toolBlur)
    #expect(map.action(for: KeyCombo("c")) == .toolCrop)
    #expect(map.action(for: KeyCombo("c", .command)) == .copyAndClose)
}

@Test func everyMarkerDrawsItsNumberInsideItsCircle() throws {
    // White on red: each circle's center pixel must be white-ish (the digit), at any position.
    let markers = [marker(30), marker(90), marker(150)].map {
        var m = $0
        m.width = .thick
        return m
    }
    let original = makeImage(width: 200, height: 40)
    let rendered = try #require(AnnotationRenderer.render(original: original, annotations: markers, scale: 1))
    for x in [30, 90, 150] {
        var whiteNearCenter = false
        for dx in -4...4 { for dy in -6...6 where gray(rendered, x: x + dx, y: 10 + dy) > 200 && greenOf(rendered, x: x + dx, y: 10 + dy) > 200 { whiteNearCenter = true } }
        #expect(whiteNearCenter, "marker at \(x) has no digit")
    }
}

private func greenOf(_ image: CGImage, x: Int, y: Int) -> Int {
    var data = [UInt8](repeating: 0, count: 4)
    let ctx = CGContext(data: &data, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
    return Int(data[1])
}
