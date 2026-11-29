import CoreGraphics
import Foundation
import Testing
@testable import SnappierCore

private func rect(_ r: CGRect, color: AnnotationColor = .red, width: StrokeWidth = .medium) -> Annotation {
    Annotation(shape: .rectangle(r), color: color, width: width)
}

// MARK: Document and undo

@Test func undoAndRedoWalkThroughChanges() {
    var doc = EditorDocument()
    let a = rect(CGRect(x: 0, y: 0, width: 10, height: 10))
    let b = rect(CGRect(x: 20, y: 20, width: 10, height: 10))
    doc.add(a)
    doc.add(b)
    #expect(doc.annotations.map(\.id) == [a.id, b.id])
    doc.undo()
    #expect(doc.annotations.map(\.id) == [a.id])
    doc.redo()
    #expect(doc.annotations.map(\.id) == [a.id, b.id])
    doc.undo(); doc.undo()
    #expect(doc.annotations.isEmpty && !doc.canUndo && doc.canRedo)
}

@Test func newChangeClearsRedo() {
    var doc = EditorDocument()
    doc.add(rect(.init(x: 0, y: 0, width: 5, height: 5)))
    doc.undo()
    doc.add(rect(.init(x: 1, y: 1, width: 5, height: 5)))
    #expect(!doc.canRedo)
}

@Test func moveAndRemoveAreUndoable() {
    var doc = EditorDocument()
    let a = rect(CGRect(x: 0, y: 0, width: 10, height: 10))
    doc.add(a)
    doc.update(a.offset(by: CGVector(dx: 5, dy: 7)))
    #expect(doc.annotations.first?.shape == .rectangle(CGRect(x: 5, y: 7, width: 10, height: 10)))
    doc.remove(id: a.id)
    #expect(doc.annotations.isEmpty)
    doc.undo()
    doc.undo()
    #expect(doc.annotations == [a])
}

@Test func applyingTheSameListIsNotAStep() {
    var doc = EditorDocument(annotations: [rect(.init(x: 0, y: 0, width: 5, height: 5))])
    doc.apply(doc.annotations)
    #expect(!doc.canUndo && !doc.hasChanges)
}

// MARK: Geometry

@Test func rectangleIsHitOnItsOutlineOnly() {
    let a = rect(CGRect(x: 100, y: 100, width: 200, height: 100), width: .thin)
    #expect(AnnotationGeometry.hitTest(a, at: CGPoint(x: 100, y: 150), tolerance: 4, scale: 1))
    #expect(AnnotationGeometry.hitTest(a, at: CGPoint(x: 200, y: 203), tolerance: 4, scale: 1))
    #expect(!AnnotationGeometry.hitTest(a, at: CGPoint(x: 200, y: 150), tolerance: 4, scale: 1))
    #expect(!AnnotationGeometry.hitTest(a, at: CGPoint(x: 50, y: 50), tolerance: 4, scale: 1))
}

@Test func arrowAndPenAreHitNearTheirLine() {
    let arrow = Annotation(shape: .arrow(from: .init(x: 0, y: 0), to: .init(x: 100, y: 0)), color: .red, width: .thin)
    #expect(AnnotationGeometry.hitTest(arrow, at: CGPoint(x: 50, y: 3), tolerance: 3, scale: 1))
    #expect(!AnnotationGeometry.hitTest(arrow, at: CGPoint(x: 50, y: 30), tolerance: 3, scale: 1))
    let pen = Annotation(shape: .pen([.init(x: 0, y: 0), .init(x: 10, y: 10), .init(x: 20, y: 0)]), color: .blue, width: .thin)
    #expect(AnnotationGeometry.hitTest(pen, at: CGPoint(x: 15, y: 5), tolerance: 2, scale: 1))
    #expect(!AnnotationGeometry.hitTest(pen, at: CGPoint(x: 10, y: 0), tolerance: 2, scale: 1))
}

@Test func topmostPicksTheLastDrawn() {
    let below = rect(CGRect(x: 0, y: 0, width: 100, height: 100))
    let above = rect(CGRect(x: 0, y: 0, width: 50, height: 50))
    let hit = AnnotationGeometry.topmost(in: [below, above], at: CGPoint(x: 0, y: 25), tolerance: 3, scale: 1)
    #expect(hit?.id == above.id)
}

@Test func cornerDragKeepsTheOppositeCornerFixed() {
    let a = rect(CGRect(x: 10, y: 10, width: 20, height: 20))
    let moved = AnnotationGeometry.moving(.bottomRight, of: a, to: CGPoint(x: 50, y: 60), scale: 1)
    #expect(moved.shape == .rectangle(CGRect(x: 10, y: 10, width: 40, height: 50)))
    let flipped = AnnotationGeometry.moving(.bottomRight, of: a, to: CGPoint(x: 0, y: 0), scale: 1)
    #expect(flipped.shape == .rectangle(CGRect(x: 0, y: 0, width: 10, height: 10)))
}

@Test func degenerateAnnotationsAreDetected() {
    #expect(rect(CGRect(x: 0, y: 0, width: 1, height: 30)).isDegenerate)
    #expect(Annotation(shape: .text(origin: .zero, string: "  \n"), color: .red, width: .thin).isDegenerate)
    #expect(!Annotation(shape: .text(origin: .zero, string: "Hi"), color: .red, width: .thin).isDegenerate)
}

@Test func widthsStepWithinThree() {
    #expect(StrokeWidth.thin.thinner == .thin)
    #expect(StrokeWidth.thin.thicker == .medium)
    #expect(StrokeWidth.thick.thicker == .thick)
}

// MARK: Keymap

@Test func editorKeymapFindsActionsByCombo() {
    let map = Keymap<EditorAction>.editorDefaults
    #expect(map.action(for: KeyCombo("R")) == .toolRectangle)
    #expect(map.action(for: KeyCombo("z", [.command, .shift])) == .redo)
    #expect(map.action(for: KeyCombo("y", .command)) == .redoAlternate)
    #expect(map.action(for: KeyCombo("r", .command)) == nil)
    #expect(map.combo(for: .copyAndClose)?.displayString == "⌘C")
    #expect(map.combo(for: .redo)?.displayString == "⇧⌘Z")
}

@Test func editorKeymapHasNoDuplicateCombos() {
    let combos = Array(Keymap<EditorAction>.editorDefaults.bindings.values)
    #expect(Set(combos).count == combos.count)
    #expect(Keymap<EditorAction>.editorDefaults.bindings.count == EditorAction.allCases.count)
}

// MARK: Companion file

@Test func companionFileRoundTrips() throws {
    let annotations = [
        rect(CGRect(x: 1, y: 2, width: 3, height: 4)),
        Annotation(shape: .text(origin: .init(x: 5, y: 6), string: "Hello\nworld"), color: .blue, width: .thick),
        Annotation(shape: .pen([.init(x: 0, y: 0), .init(x: 1, y: 1)]), color: .green, width: .thin),
        Annotation(shape: .arrow(from: .zero, to: .init(x: 9, y: 9)), color: .black, width: .medium),
    ]
    let file = CompanionFile(originalPNG: Data([1, 2, 3]), scale: 2, annotations: annotations)
    let decoded = try CompanionFile.decode(file.encoded())
    #expect(decoded == file)
}

@Test func companionURLIsHiddenBesideTheRenderedImage() {
    let png = URL(fileURLWithPath: "/tmp/Lib/Snappier 2026-11-29 at 10.00.00.png")
    let companion = CompanionFile.url(for: png)
    #expect(companion.path == "/tmp/Lib/.Snappier 2026-11-29 at 10.00.00.png.snappier")
    #expect(CompanionFile.renderedURL(forCompanion: companion) == png)
    #expect(CompanionFile.renderedURL(forCompanion: png) == nil)
}

@Test func companionFileWritesAndReads() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let png = folder.appendingPathComponent("Snappier x.png")
    #expect(try CompanionFile.read(for: png) == nil)
    let file = CompanionFile(originalPNG: Data([9]), scale: 1, annotations: [rect(.init(x: 0, y: 0, width: 5, height: 5))])
    try file.write(for: png)
    #expect(try CompanionFile.read(for: png) == file)
}

// MARK: Rendering

@Test func renderKeepsSizeAndColorSpace() throws {
    let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
    let ctx = CGContext(data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
                        space: p3, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(gray: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 20))
    let original = ctx.makeImage()!
    let rendered = try #require(AnnotationRenderer.render(
        original: original,
        annotations: [rect(CGRect(x: 5, y: 5, width: 20, height: 10))],
        scale: 2
    ))
    #expect(rendered.width == 40 && rendered.height == 20)
    #expect(rendered.colorSpace?.name == CGColorSpace.displayP3)
}

@Test func renderDrawsAtTopLeftOrigin() throws {
    let original = makeImage(width: 20, height: 20)
    // A thick black rectangle in the top-left corner.
    let mark = Annotation(shape: .rectangle(CGRect(x: 2, y: 2, width: 4, height: 4)), color: .black, width: .thick)
    let rendered = try #require(AnnotationRenderer.render(original: original, annotations: [mark], scale: 1))
    #expect(pixel(rendered, x: 4, y: 4).red < 0.1)   // top-left: black
    #expect(pixel(rendered, x: 4, y: 16).red > 0.9)  // bottom-left: still red
}

private func pixel(_ image: CGImage, x: Int, y: Int) -> (red: CGFloat, alpha: CGFloat) {
    var data = [UInt8](repeating: 0, count: 4)
    let ctx = CGContext(data: &data, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    // Draw so that image pixel (x, y) from the top lands on the 1×1 context.
    ctx.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
    return (CGFloat(data[0]) / 255, CGFloat(data[3]) / 255)
}

@Test func textBoundsGrowWithSizeAndLines() {
    let small = AnnotationRenderer.textBounds("Hello", at: .zero, size: 16)
    let large = AnnotationRenderer.textBounds("Hello", at: .zero, size: 32)
    let twoLines = AnnotationRenderer.textBounds("Hello\nThere", at: .zero, size: 16)
    #expect(large.width > small.width * 1.8)
    #expect(twoLines.height > small.height * 1.8)
}
