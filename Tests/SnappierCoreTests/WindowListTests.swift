import CoreGraphics
import Testing

@testable import SnappierCore

private func entry(
    id: Int, pid: Int, layer: Int, alpha: Double, cg: CGRect,
    onscreen: Bool = true, sharing: Int = 1
) -> [String: Any] {
    [
        String(kCGWindowNumber): id,
        String(kCGWindowOwnerPID): pid,
        String(kCGWindowLayer): layer,
        String(kCGWindowAlpha): alpha,
        String(kCGWindowBounds): cg.dictionaryRepresentation,
        String(kCGWindowIsOnscreen): onscreen,
        String(kCGWindowSharingState): sharing,
    ]
}

@Test func parseKeepsOrderAndFiltersNonWindows() {
    let entries = [
        entry(id: 1, pid: 10, layer: 25, alpha: 1, cg: CGRect(x: 0, y: 0, width: 30, height: 24)),
        entry(id: 2, pid: 11, layer: 0, alpha: 1, cg: CGRect(x: 100, y: 50, width: 800, height: 600)),
        entry(id: 3, pid: 99, layer: 0, alpha: 1, cg: CGRect(x: 0, y: 0, width: 400, height: 400)),
        entry(id: 4, pid: 12, layer: 0, alpha: 0, cg: CGRect(x: 0, y: 0, width: 400, height: 400)),
        entry(id: 5, pid: 13, layer: 0, alpha: 1, cg: CGRect(x: 0, y: 0, width: 10, height: 400)),
        entry(id: 7, pid: 15, layer: 0, alpha: 1, cg: CGRect(x: 0, y: 0, width: 400, height: 400), onscreen: false),
        entry(id: 8, pid: 16, layer: 0, alpha: 1, cg: CGRect(x: 0, y: 0, width: 400, height: 400), sharing: 0),
        entry(id: 6, pid: 14, layer: 0, alpha: 1, cg: CGRect(x: 50, y: 40, width: 1000, height: 700)),
    ]
    let windows = WindowList.parse(entries, primaryHeight: 1440, excludingPID: 99)
    #expect(windows.map(\.id) == [2, 6])
    #expect(windows[0].frame == CGRect(x: 100, y: 790, width: 800, height: 600))
}

@Test func topmostPicksFrontWindowAtPoint() {
    let front = WindowInfo(id: 2, frame: CGRect(x: 100, y: 790, width: 800, height: 600), ownerPID: 11)
    let back = WindowInfo(id: 6, frame: CGRect(x: 50, y: 700, width: 1000, height: 700), ownerPID: 14)
    #expect(WindowList.topmost(at: CGPoint(x: 500, y: 1000), in: [front, back])?.id == 2)
    #expect(WindowList.topmost(at: CGPoint(x: 60, y: 710), in: [front, back])?.id == 6)
    #expect(WindowList.topmost(at: CGPoint(x: 2000, y: 100), in: [front, back]) == nil)
}
