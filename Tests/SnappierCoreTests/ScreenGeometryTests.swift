import CoreGraphics
import Testing
@testable import SnappierCore

@Test func cgRectOnPrimaryConvertsToAppKit() {
    #expect(ScreenGeometry.appKitRect(fromCG: CGRect(x: 100, y: 50, width: 800, height: 600), primaryHeight: 1440)
            == CGRect(x: 100, y: 790, width: 800, height: 600))
}

@Test func cgRectOnSecondaryConvertsWithPrimaryHeight() {
    #expect(ScreenGeometry.appKitRect(fromCG: CGRect(x: -1400, y: 500, width: 300, height: 200), primaryHeight: 1440)
            == CGRect(x: -1400, y: 740, width: 300, height: 200))
}

@Test func sharedEdgeBelongsToRightDisplay() {
    #expect(ScreenGeometry.screenIndex(containing: CGPoint(x: 0, y: 500), frames: [external, builtIn]) == 0)
}

@Test func topEdgeBelongsToThatDisplay() {
    #expect(ScreenGeometry.screenIndex(containing: CGPoint(x: -700, y: 982), frames: [external, builtIn]) == 1)
}

@Test func pointOutsideFallsBackToNearestDisplay() {
    #expect(ScreenGeometry.screenIndex(containing: CGPoint(x: 2560, y: 0), frames: [external, builtIn]) == 0)
    #expect(ScreenGeometry.screenIndex(containing: CGPoint(x: -1512, y: 0), frames: [external, builtIn]) == 1)
    #expect(ScreenGeometry.screenIndex(containing: CGPoint(x: 0, y: 0), frames: [external, builtIn]) == 0) // tie: first wins
}

@Test func noFramesGivesNil() {
    #expect(ScreenGeometry.screenIndex(containing: .zero, frames: []) == nil)
}
