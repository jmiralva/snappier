import CoreGraphics
import Testing
@testable import SnappierCore

@Test func shiftKeepsAWobblyUnderlineFlat() {
    let end = AnnotationGeometry.snappedToAngle(from: CGPoint(x: 10, y: 50), to: CGPoint(x: 210, y: 57))
    #expect(end.y == 50)
    #expect(abs(end.x - 210) < 0.001)
}

@Test func shiftSnapsToVerticalAndDiagonal() {
    let up = AnnotationGeometry.snappedToAngle(from: .zero, to: CGPoint(x: 4, y: -100))
    #expect(up.x == 0)
    #expect(abs(up.y + 100) < 0.001)
    let diagonal = AnnotationGeometry.snappedToAngle(from: .zero, to: CGPoint(x: 100, y: 90))
    #expect(abs(diagonal.x - diagonal.y) < 0.001)
}

@Test func shiftLeftwardStaysLeftward() {
    let end = AnnotationGeometry.snappedToAngle(from: CGPoint(x: 300, y: 20), to: CGPoint(x: 100, y: 15))
    #expect(end.y == 20)
    #expect(abs(end.x - 100) < 0.001)
}

@Test func shiftMakesSquaresInAnyDirection() {
    #expect(AnnotationGeometry.squareCorner(from: .zero, to: CGPoint(x: 50, y: 20)) == CGPoint(x: 50, y: 50))
    #expect(AnnotationGeometry.squareCorner(from: .zero, to: CGPoint(x: -10, y: -40)) == CGPoint(x: -40, y: -40))
}
