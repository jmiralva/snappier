import Testing
import Foundation
import CoreGraphics
import CoreText
@testable import SnappierCore

/// White image with black lines of text, drawn top to bottom.
private func textImage(_ lines: [String], width: Int = 900, lineHeight: CGFloat = 60) -> CGImage {
    let height = Int(lineHeight) * (lines.count + 1)
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let font = CTFontCreateWithName("Helvetica" as CFString, 36, nil)
    for (i, line) in lines.enumerated() {
        let attributed = NSAttributedString(string: line, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 0, green: 0, blue: 0, alpha: 1),
        ])
        let ctLine = CTLineCreateWithAttributedString(attributed)
        context.textPosition = CGPoint(x: 30, y: CGFloat(height) - lineHeight * CGFloat(i + 1))
        CTLineDraw(ctLine, context)
    }
    return context.makeImage()!
}

@Test func recognizesLinesInReadingOrder() async throws {
    let image = textImage(["Quarterly revenue report", "Snappier finds this text", "Third line here"])
    let text = try await TextRecognition.text(in: image)
    let lines = text.split(separator: "\n").map(String.init)
    #expect(lines.count == 3)
    #expect(lines.first == "Quarterly revenue report")
    #expect(lines.last == "Third line here")
}

@Test func blankImageHasNoText() async throws {
    #expect(try await TextRecognition.text(in: textImage([])) == "")
}

@Test func linesSortTopToBottomThenLeftToRight() {
    // Vision boxes: origin at the bottom left.
    let text = TextRecognition.lines(from: [
        ("bottom", CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.05)),
        ("top right", CGRect(x: 0.6, y: 0.81, width: 0.3, height: 0.05)),
        ("top left", CGRect(x: 0.1, y: 0.8, width: 0.3, height: 0.05)),
        ("  ", CGRect(x: 0.1, y: 0.5, width: 0.3, height: 0.05)),
    ])
    #expect(text == "top left\ntop right\nbottom")
}

@Test func indexMatchesEveryWordIgnoringCaseAndAccents() {
    var index = TextIndex()
    let d = Date(timeIntervalSinceReferenceDate: 1000)
    index.set("Café menu\nPrices for Tuesday", forFileNamed: "a.png", modified: d)
    index.set("Invoice for Tuesday", forFileNamed: "b.png", modified: d)
    #expect(index.matches("cafe") == ["a.png"])
    #expect(index.matches("TUESDAY") == ["a.png", "b.png"])
    #expect(index.matches("tuesday invoice") == ["b.png"])
    #expect(index.matches("tues") == ["a.png", "b.png"])
    #expect(index.matches("   ").isEmpty)
    #expect(index.matches("missing").isEmpty)
}

@Test func indexKnowsWhatIsStale() {
    var index = TextIndex()
    let d = Date(timeIntervalSinceReferenceDate: 1000)
    #expect(index.needsIndexing(fileNamed: "a.png", modified: d))
    index.set("x", forFileNamed: "a.png", modified: d)
    #expect(!index.needsIndexing(fileNamed: "a.png", modified: d))
    #expect(index.needsIndexing(fileNamed: "a.png", modified: d.addingTimeInterval(5)))
    #expect(index.text(forFileNamed: "a.png", modified: d) == "x")
    let pruned = index.prune(keeping: ["b.png"])
    #expect(pruned)
    #expect(index.entries.isEmpty)
    let prunedAgain = index.prune(keeping: [])
    #expect(!prunedAgain)
}

@Test func indexSurvivesSaveAndLoad() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("TextIndex-\(UUID().uuidString)/TextIndex.json")
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    var index = TextIndex()
    let modified = Date() // fractional seconds
    index.set("hello", forFileNamed: "a.png", modified: modified)
    try index.save(to: url)
    let loaded = TextIndex.load(from: url)
    #expect(loaded.text(forFileNamed: "a.png", modified: modified) == "hello")
    // A missing or broken file gives an empty index rather than an error.
    try Data("nonsense".utf8).write(to: url)
    #expect(TextIndex.load(from: url).entries.isEmpty)
}

@Test func copyTextAndFindAreBound() {
    #expect(Keymap<EditorAction>.editorDefaults.action(for: KeyCombo("t", .command)) == .copyText)
    #expect(Keymap<HistoryAction>.historyDefaults.action(for: KeyCombo("f", .command)) == .find)
}
