import Testing
import Foundation
@testable import SnappierCore

let utc = TimeZone(identifier: "UTC")!
func date(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

@Test func screenshotName() {
    #expect(CaptureNaming.fileName(for: date("2026-11-27T16:45:03Z"), kind: .screenshot, timeZone: utc)
            == "Snappier 2026-11-27 at 16.45.03.png")
}
@Test func recordingName() {
    #expect(CaptureNaming.fileName(for: date("2026-11-27T16:45:03Z"), kind: .recording, timeZone: utc)
            == "Snappier 2026-11-27 at 16.45.03.mp4")
}
@Test func morningUsesZeroPadded24Hour() {
    #expect(CaptureNaming.baseName(for: date("2026-01-05T09:05:07Z"), timeZone: utc)
            == "Snappier 2026-01-05 at 09.05.07")
}
@Test func eveningUses24Hour() {
    #expect(CaptureNaming.baseName(for: date("2026-11-27T21:00:00Z"), timeZone: utc)
            == "Snappier 2026-11-27 at 21.00.00")
}
