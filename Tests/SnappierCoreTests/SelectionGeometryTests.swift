import CoreGraphics
import Testing
@testable import SnappierCore

@Test func selectionNormalizesReversedDrag() {
    #expect(SelectionGeometry.rect(from: CGPoint(x: 300, y: 200), to: CGPoint(x: 100, y: 50), within: external)
            == CGRect(x: 100, y: 50, width: 200, height: 150))
}

@Test func selectionClampsToStartingDisplay() {
    let local = CGRect(origin: .zero, size: builtIn.size)
    #expect(SelectionGeometry.rect(from: CGPoint(x: 1400, y: 900), to: CGPoint(x: 1700, y: 1100), within: local)
            == CGRect(x: 1400, y: 900, width: 112, height: 82))
}

@Test func retinaPixelRectFlipsAndScales() {
    #expect(SelectionGeometry.pixelRect(forLocal: CGRect(x: 10, y: 20, width: 100, height: 50), displayHeight: 982, scale: 2)
            == CGRect(x: 20, y: 1824, width: 200, height: 100))
}

@Test func fractionalEdgesRoundIndependently() {
    #expect(SelectionGeometry.pixelRect(forLocal: CGRect(x: 10.3, y: 20.2, width: 100.4, height: 50.1), displayHeight: 982, scale: 2)
            == CGRect(x: 21, y: 1823, width: 200, height: 101))
}

@Test func sizeTextUsesMultiplicationSign() {
    #expect(SelectionGeometry.sizeText(CGRect(x: 0, y: 0, width: 1280, height: 720)) == "1280 \u{00D7} 720")
}

@Test func tinySelectionIsNotLargeEnough() {
    #expect(!SelectionGeometry.isLargeEnough(CGRect(x: 0, y: 0, width: 2.9, height: 40)))
    #expect(SelectionGeometry.isLargeEnough(CGRect(x: 0, y: 0, width: 3, height: 3)))
}
