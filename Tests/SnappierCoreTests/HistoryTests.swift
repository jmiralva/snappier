import Testing
import Foundation
import CoreGraphics
@testable import SnappierCore

private func tmpFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("SnappierHistoryTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private let pacific = TimeZone(identifier: "America/Los_Angeles")!
private let kolkata = TimeZone(identifier: "Asia/Kolkata")!

private func item(_ name: String, _ iso: String) -> CaptureItem {
    CaptureItem(url: URL(fileURLWithPath: "/tmp/\(name)"), kind: .screenshot, capturedAt: date(iso))
}

// MARK: Naming outside UTC

@Test func namingUsesTheGivenTimeZone() {
    let d = date("2026-11-27T23:30:00Z")
    #expect(CaptureNaming.baseName(for: d, timeZone: pacific) == "Snappier 2026-11-27 at 15.30.00")
    // Half-hour offset, and the date rolls over.
    #expect(CaptureNaming.baseName(for: d, timeZone: kolkata) == "Snappier 2026-11-28 at 05.00.00")
}

@Test func parseRoundTripsInAnyTimeZone() throws {
    let d = date("2026-03-08T10:15:42Z") // US DST starts that day
    for zone in [utc, pacific, kolkata] {
        let name = CaptureNaming.fileName(for: d, kind: .screenshot, timeZone: zone)
        let parsed = try #require(CaptureNaming.parse(fileName: name, timeZone: zone))
        #expect(parsed.date == d)
        #expect(parsed.kind == .screenshot)
    }
}

@Test func parseAcceptsCollisionSuffixAndRecordings() throws {
    let parsed = try #require(CaptureNaming.parse(fileName: "Snappier 2026-11-27 at 16.45.03 (12).mp4", timeZone: utc))
    #expect(parsed.date == date("2026-11-27T16:45:03Z"))
    #expect(parsed.kind == .recording)
}

@Test func parseRejectsOtherFiles() {
    for name in [
        "Screenshot 2026-11-27 at 16.45.03.png",
        "Snappier 2026-11-27 at 16.45.03.jpg",
        "Snappier 2026-11-27.png",
        "Snappier 2026-11-27 at 16.45.03 (x).png",
        ".Snappier 2026-11-27 at 16.45.03.png.snappier",
        "notes.txt",
    ] {
        #expect(CaptureNaming.parse(fileName: name, timeZone: utc) == nil, "\(name)")
    }
}

// MARK: Listing

@Test func listingIsNewestFirstAndSkipsForeignFiles() throws {
    let folder = try tmpFolder(); defer { try? FileManager.default.removeItem(at: folder) }
    let names = [
        "Snappier 2026-11-27 at 16.45.03.png",
        "Snappier 2026-11-27 at 16.45.03 (2).png",
        "Snappier 2026-11-28 at 09.00.00.png",
        "Snappier 2026-11-26 at 09.00.00.mp4",
        "holiday.png",
        ".Snappier 2026-11-28 at 09.00.00.png.snappier",
        ".snappier-saving-ABC.png",
    ]
    for name in names { try Data([1]).write(to: folder.appendingPathComponent(name)) }
    let items = Library(folder: folder).items(timeZone: utc)
    #expect(items.map(\.url.lastPathComponent) == [
        "Snappier 2026-11-28 at 09.00.00.png",
        "Snappier 2026-11-27 at 16.45.03 (2).png",
        "Snappier 2026-11-27 at 16.45.03.png",
        "Snappier 2026-11-26 at 09.00.00.mp4",
    ])
    #expect(items.last?.kind == .recording)
}

@Test func missingFolderListsNothing() {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("nope-\(UUID().uuidString)")
    #expect(Library(folder: folder).items().isEmpty)
}

@Test func orphanedCompanionFilesAreFound() throws {
    let folder = try tmpFolder(); defer { try? FileManager.default.removeItem(at: folder) }
    let kept = folder.appendingPathComponent("Snappier 2026-11-27 at 16.45.03.png")
    try Data([1]).write(to: kept)
    try Data([1]).write(to: CompanionFile.url(for: kept))
    let gone = folder.appendingPathComponent("Snappier 2026-11-27 at 17.00.00.png")
    try Data([1]).write(to: CompanionFile.url(for: gone))
    #expect(Library(folder: folder).orphanedCompanionFiles().map(\.lastPathComponent) == [CompanionFile.url(for: gone).lastPathComponent])
}

@Test func saveLeavesNoTemporaryFiles() throws {
    let folder = try tmpFolder(); defer { try? FileManager.default.removeItem(at: folder) }
    let lib = Library(folder: folder)
    let d = date("2026-11-27T16:45:03Z")
    _ = try lib.saveScreenshot(Data([1]), capturedAt: d)
    _ = try lib.saveScreenshot(Data([2]), capturedAt: d)
    let all = try FileManager.default.contentsOfDirectory(atPath: folder.path)
    #expect(all.count == 2)
    #expect(!all.contains { $0.hasPrefix(".") })
}

@Test func moveToTrashTakesTheCompanionFile() throws {
    let folder = try tmpFolder(); defer { try? FileManager.default.removeItem(at: folder) }
    let lib = Library(folder: folder)
    let url = try lib.saveScreenshot(Data([1]), capturedAt: .now)
    try Data([1]).write(to: CompanionFile.url(for: url))
    try lib.moveToTrash(url, using: { try FileManager.default.removeItem(at: $0) })
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
}

// MARK: Groups

@Test func groupsByDay() {
    var cal = Calendar(identifier: .gregorian); cal.timeZone = utc
    let now = date("2026-11-30T10:00:00Z") // a Monday
    #expect(HistoryGroup.group(for: date("2026-11-30T00:00:00Z"), now: now, calendar: cal) == .today)
    #expect(HistoryGroup.group(for: date("2026-11-29T23:59:59Z"), now: now, calendar: cal) == .yesterday)
    #expect(HistoryGroup.group(for: date("2026-11-29T00:00:00Z"), now: now, calendar: cal) == .yesterday)
    #expect(HistoryGroup.group(for: date("2026-11-28T12:00:00Z"), now: now, calendar: cal) == .thisWeek)
    #expect(HistoryGroup.group(for: date("2026-11-24T00:00:00Z"), now: now, calendar: cal) == .thisWeek)
    #expect(HistoryGroup.group(for: date("2026-11-23T23:59:59Z"), now: now, calendar: cal) == .earlier)
    // A clock set wrong puts a future Capture under Today, not nowhere.
    #expect(HistoryGroup.group(for: date("2026-12-05T00:00:00Z"), now: now, calendar: cal) == .today)
}

@Test func groupedSkipsEmptyGroupsAndKeepsOrder() {
    var cal = Calendar(identifier: .gregorian); cal.timeZone = utc
    let now = date("2026-11-30T10:00:00Z")
    let items = [item("a", "2026-11-30T09:00:00Z"), item("b", "2026-11-30T08:00:00Z"), item("c", "2026-10-01T08:00:00Z")]
    let grouped = HistoryGroup.grouped(items, now: now, calendar: cal)
    #expect(grouped.map(\.0) == [.today, .earlier])
    #expect(grouped[0].1.map(\.url.lastPathComponent) == ["a", "b"])
}

// MARK: Layout

@Test func layoutPutsThreePerRowUnderHeaders() throws {
    let items = (0..<4).map { item("\($0)", "2026-11-30T0\($0):00:00Z") }
    let layout = HistoryLayout(width: 372, groups: [(.today, items), (.earlier, [item("x", "2026-01-01T00:00:00Z")])])
    #expect(layout.sections.count == 2)
    let cells = layout.sections[0].cells
    #expect(cells[0].rect.minY == cells[2].rect.minY)
    #expect(cells[3].rect.minY > cells[0].rect.maxY)
    #expect(cells[3].rect.minX == cells[0].rect.minX)
    #expect(cells[0].rect.minY >= layout.sections[0].headerRect.maxY)
    #expect(layout.sections[1].headerRect.minY > cells[3].rect.maxY)
    #expect(layout.height > layout.sections[1].cells[0].rect.maxY)
    // Cells fit inside the insets and don't overlap.
    #expect(cells[2].rect.maxX <= 372 - 12 + 0.5)
    #expect(cells[1].rect.minX > cells[0].rect.maxX)
    let point = CGPoint(x: cells[1].rect.midX, y: cells[1].rect.midY)
    #expect(layout.item(at: point)?.url == items[1].url)
    #expect(layout.item(at: CGPoint(x: 1, y: 1)) == nil)
}

// MARK: Selection and keys

@Test func selectionTogglesSelectsAllAndPrunes() {
    let items = [item("a", "2026-11-30T09:00:00Z"), item("b", "2026-11-30T08:00:00Z"), item("c", "2026-11-30T07:00:00Z")]
    var s = HistorySelection()
    s.toggle(items[2].url); s.toggle(items[0].url)
    #expect(s.ordered(in: items) == [items[0].url, items[2].url])
    s.toggle(items[0].url)
    #expect(!s.contains(items[0].url))
    s.selectAll(items)
    #expect(s.urls.count == 3)
    s.prune(keeping: Array(items.prefix(1)))
    #expect(s.urls == [items[0].url])
    s.clear()
    #expect(s.isEmpty)
}

@Test func historyKeysMatchTheSpec() {
    let map = Keymap<HistoryAction>.historyDefaults
    #expect(map.action(for: KeyCombo("e")) == .edit)
    #expect(map.action(for: KeyCombo("c")) == .copy)
    #expect(map.action(for: KeyCombo("d")) == .trash)
    #expect(map.action(for: KeyCombo(KeyCombo.Named.space)) == .toggleSelection)
    #expect(map.action(for: KeyCombo("a", .command)) == .selectAll)
    #expect(map.action(for: KeyCombo("d", .command)) == .trashSelected)
    #expect(map.action(for: KeyCombo("v", .command)) == .paste)
    #expect(Set(map.bindings.values).count == HistoryAction.allCases.count)
}
