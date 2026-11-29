import Foundation
import Testing
@testable import SnappierCore

@Suite struct AutoDeleteTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func item(_ name: String, daysAgo: Double) -> CaptureItem {
        CaptureItem(url: URL(fileURLWithPath: "/tmp/\(name)"), kind: .screenshot, capturedAt: now.addingTimeInterval(-daysAgo * 86400))
    }

    @Test func picksOnlyCapturesPastThePeriod() {
        let items = [item("a.png", daysAgo: 0.5), item("b.png", daysAgo: 6.9), item("c.png", daysAgo: 7.1), item("d.png", daysAgo: 40)]
        let expired = AutoDelete.expired(items, days: 7, now: now, isKept: { _ in false })
        #expect(expired.map(\.url.lastPathComponent) == ["c.png", "d.png"])
    }

    @Test func keptCapturesAreNeverPicked() {
        let items = [item("old.png", daysAgo: 100), item("kept.png", daysAgo: 100)]
        let expired = AutoDelete.expired(items, days: 1, now: now, isKept: { $0.lastPathComponent == "kept.png" })
        #expect(expired.map(\.url.lastPathComponent) == ["old.png"])
    }

    @Test func exactlyAtTheCutoffStays() {
        let items = [item("edge.png", daysAgo: 7)]
        #expect(AutoDelete.expired(items, days: 7, now: now, isKept: { _ in false }).isEmpty)
    }

    @Test func periodIsClampedToOneThroughThreeSixtyFive() {
        #expect(AutoDelete.clampedDays(0) == 1)
        #expect(AutoDelete.clampedDays(-5) == 1)
        #expect(AutoDelete.clampedDays(400) == 365)
        #expect(AutoDelete.clampedDays(30) == 30)
    }

    @Test func periodText() {
        #expect(AutoDelete.periodText(days: 1) == "1 day")
        #expect(AutoDelete.periodText(days: 7) == "7 days")
    }

    @Test func onlySnappierNamedFilesAreEverCandidates() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("AutoDelete-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in ["Snappier 2020-01-01 at 10.00.00.png", "Holiday 2020.png", "notes.txt", "Snappier 2020-01-01 at 10.00.00.png.snappier"] {
            try Data().write(to: folder.appendingPathComponent(name))
        }
        let items = Library(folder: folder).items()
        let expired = AutoDelete.expired(items, days: 1, now: now, isKept: { _ in false })
        #expect(expired.map(\.url.lastPathComponent) == ["Snappier 2020-01-01 at 10.00.00.png"])
    }

    @Test func keptMarkerRoundTripsOnAFile() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Kept-\(UUID().uuidString).png")
        try Data([1, 2, 3]).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(!KeptMarker.isKept(url))
        try KeptMarker.setKept(true, for: url)
        #expect(KeptMarker.isKept(url))
        try KeptMarker.setKept(false, for: url)
        #expect(!KeptMarker.isKept(url))
        // Clearing twice is fine.
        try KeptMarker.setKept(false, for: url)
    }

    @Test func autoDeletePreferencesDefaultOffAndSeven() {
        let preferences = Preferences(defaults: UserDefaults(suiteName: "AutoDeleteTests-\(UUID().uuidString)")!)
        #expect(!preferences.autoDeleteEnabled)
        #expect(preferences.autoDeleteDays == 7)
        #expect(preferences.activeAutoDeleteDays == nil)
        preferences.autoDeleteEnabled = true
        preferences.autoDeleteDays = 500
        #expect(preferences.activeAutoDeleteDays == 365)
    }

    @Test func historyHasAKeepKey() {
        #expect(Keymap<HistoryAction>.historyDefaults.combo(for: .keep) == KeyCombo("k"))
    }
}
