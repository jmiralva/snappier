import Testing
import Foundation
import CoreGraphics
@testable import SnappierCore

@Test func sourceRectFlipsToTopLeftAndSnapsToPixels() {
    // Display 982 pt tall at 2x; Selection 10 pt from the bottom.
    let rect = RecordingRules.sourceRect(forLocal: CGRect(x: 100.3, y: 10, width: 200.2, height: 100.1), displayHeight: 982, scale: 2)
    #expect(rect.minY == 872)
    #expect(rect.minX == 100.5)
    let size = RecordingRules.outputSize(for: CGSize(width: 200.2, height: 100.1), scale: 2)
    #expect(CGFloat(size.width) == rect.width * 2)
    #expect(CGFloat(size.height) == rect.height * 2)
}

@Test func outputSizeIsEvenAndRetina() {
    let a = RecordingRules.outputSize(for: CGSize(width: 101, height: 51), scale: 1)
    #expect(a.width % 2 == 0 && a.height % 2 == 0)
    #expect(abs(a.width - 101) <= 1 && abs(a.height - 51) <= 1)
    let b = RecordingRules.outputSize(for: CGSize(width: 1512, height: 982), scale: 2)
    #expect(b.width == 3024 && b.height == 1964)
    let tiny = RecordingRules.outputSize(for: CGSize(width: 0.2, height: 0.2), scale: 1)
    #expect(tiny.width == 2 && tiny.height == 2)
}

@Test func durationText() {
    #expect(RecordingRules.durationText(0) == "0:00")
    #expect(RecordingRules.durationText(6.6) == "0:07")
    #expect(RecordingRules.durationText(299.4) == "4:59")
    #expect(RecordingRules.durationText(3723) == "1:02:03")
}

@Test func overlayKeysMatchTheSpec() {
    let map = Keymap<OverlayAction>.overlayDefaults
    #expect(map.action(for: KeyCombo("s")) == .screenshotMode)
    #expect(map.action(for: KeyCombo("v")) == .recordingMode)
    #expect(map.action(for: KeyCombo("m")) == .toggleMic)
    #expect(map.action(for: KeyCombo(KeyCombo.Named.space)) == .wholeDisplay)
}

@Test func recordingMovesIntoPlaceWithItsName() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SnappierRec-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let lib = Library(folder: folder)
    let d = date("2026-11-27T16:45:03Z")
    let first = try lib.temporaryURL(for: .recording)
    try Data([1]).write(to: first)
    #expect(lib.items().isEmpty) // hidden while being written
    let url = try lib.moveIntoPlace(first, capturedAt: d, kind: .recording)
    #expect(url.lastPathComponent == CaptureNaming.fileName(for: d, kind: .recording))
    let second = try lib.temporaryURL(for: .recording)
    try Data([2]).write(to: second)
    let url2 = try lib.moveIntoPlace(second, capturedAt: d, kind: .recording)
    #expect(url2.lastPathComponent.hasSuffix(" (2).mp4"))
    #expect(!FileManager.default.fileExists(atPath: second.path))
    #expect(lib.items().count == 2)
}

@Test func staleTemporaryFilesAreFound() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SnappierRec-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let lib = Library(folder: folder)
    let temp = try lib.temporaryURL(for: .recording)
    try Data([1]).write(to: temp)
    #expect(lib.staleTemporaryFiles().isEmpty)
    #expect(lib.staleTemporaryFiles(now: Date().addingTimeInterval(2 * 24 * 3600)).map(\.lastPathComponent) == [temp.lastPathComponent])
}
