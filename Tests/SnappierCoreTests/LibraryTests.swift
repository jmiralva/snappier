import Testing
import Foundation
@testable import SnappierCore

/// A unique path under the temp directory that does not exist yet.
private func tmp() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("SnappierTests-\(UUID().uuidString)", isDirectory: true)
}

@Test func defaultFolderIsPicturesSnappier() {
    #expect(Library.defaultFolder.path.hasSuffix("/Pictures/Snappier"))
}
@Test func saveWritesBytesWithCaptureName() throws {
    let folder = tmp(); defer { try? FileManager.default.removeItem(at: folder) }
    let lib = Library(folder: folder); let d = date("2026-11-27T16:45:03Z")
    let url = try lib.saveScreenshot(Data([1, 2, 3]), capturedAt: d)
    #expect(url.lastPathComponent == CaptureNaming.fileName(for: d, kind: .screenshot))
    #expect(try Data(contentsOf: url) == Data([1, 2, 3]))
}
@Test func secondCaptureInSameSecondGetsSuffix() throws {
    let folder = tmp(); defer { try? FileManager.default.removeItem(at: folder) }
    let lib = Library(folder: folder); let d = date("2026-11-27T16:45:03Z")
    let first = try lib.saveScreenshot(Data([1]), capturedAt: d)
    let second = try lib.saveScreenshot(Data([2]), capturedAt: d)
    #expect(second.lastPathComponent == CaptureNaming.baseName(for: d) + " (2).png")
    #expect(try Data(contentsOf: first) == Data([1]))
}
@Test func saveRecreatesMissingFolder() throws {
    let folder = tmp(); defer { try? FileManager.default.removeItem(at: folder) }
    let lib = Library(folder: folder)
    try lib.ensureFolderExists()
    try FileManager.default.removeItem(at: folder)
    _ = try lib.saveScreenshot(Data([1]), capturedAt: .now)
    #expect(FileManager.default.fileExists(atPath: folder.path))
}
