import Foundation

/// One Capture found in the Library.
public struct CaptureItem: Hashable, Sendable, Identifiable {
    public let url: URL
    public let kind: CaptureKind
    /// When it was taken, read from the file name.
    public let capturedAt: Date

    public var id: URL { url }

    public init(url: URL, kind: CaptureKind, capturedAt: Date) {
        self.url = url
        self.kind = kind
        self.capturedAt = capturedAt
    }
}

extension CaptureKind {
    public init?(fileExtension ext: String) {
        switch ext.lowercased() {
        case "png": self = .screenshot
        case "mp4": self = .recording
        default: return nil
        }
    }
}

extension CaptureNaming {
    /// The capture date in a Snappier file name such as
    /// `Snappier 2026-11-29 at 10.05.03 (2).png`, or nil if the name isn't one
    /// Snappier makes. Anything else in the Library is never touched.
    public static func parse(fileName: String, timeZone: TimeZone = .current) -> (date: Date, kind: CaptureKind)? {
        let ext = (fileName as NSString).pathExtension
        guard let kind = CaptureKind(fileExtension: ext) else { return nil }
        var stem = (fileName as NSString).deletingPathExtension
        // Strip a collision suffix like " (2)".
        if let suffix = collisionSuffix(in: stem) { stem = String(stem[..<suffix.range.lowerBound]) }
        guard stem.hasPrefix("Snappier ") else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        guard let date = formatter.date(from: String(stem.dropFirst("Snappier ".count))) else { return nil }
        return (date, kind)
    }
}

extension CaptureNaming {
    /// The " (n)" at the end of a file name's stem, if any.
    static func collisionSuffix(in stem: String) -> (range: Range<String.Index>, number: Int)? {
        guard stem.hasSuffix(")"), let open = stem.range(of: " (", options: .backwards) else { return nil }
        let digits = stem[open.upperBound..<stem.index(before: stem.endIndex)]
        guard !digits.isEmpty, digits.allSatisfy(\.isASCII), let n = Int(digits) else { return nil }
        return (open.lowerBound..<stem.endIndex, n)
    }

    /// 1 for a plain name, n for " (n)".
    static func collisionNumber(in fileName: String) -> Int {
        collisionSuffix(in: (fileName as NSString).deletingPathExtension)?.number ?? 1
    }
}

extension Library {
    /// Every Capture in the folder, newest first. Hidden files, Companion
    /// files, and files Snappier didn't name are left out.
    public func items(timeZone: TimeZone = .current) -> [CaptureItem] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        )) ?? []
        return Self.items(from: urls, timeZone: timeZone)
    }

    public static func items(from urls: [URL], timeZone: TimeZone = .current) -> [CaptureItem] {
        urls.compactMap { url -> CaptureItem? in
            guard let parsed = CaptureNaming.parse(fileName: url.lastPathComponent, timeZone: timeZone) else { return nil }
            return CaptureItem(url: url, kind: parsed.kind, capturedAt: parsed.date)
        }
        .sorted {
            // Same second: " (2)" was taken after the plain name.
            $0.capturedAt != $1.capturedAt
                ? $0.capturedAt > $1.capturedAt
                : CaptureNaming.collisionNumber(in: $0.url.lastPathComponent) > CaptureNaming.collisionNumber(in: $1.url.lastPathComponent)
        }
    }

    /// Temporary files left by a save that never finished (a crash mid-Recording).
    public func staleTemporaryFiles(olderThan age: TimeInterval = 24 * 3600, now: Date = Date()) -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []
        return urls.filter { url in
            guard url.lastPathComponent.hasPrefix(".snappier-saving-") else { return false }
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return now.timeIntervalSince(modified) > age
        }
    }

    /// Companion files whose Rendered image is gone (deleted or moved in Finder).
    public func orphanedCompanionFiles() -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { url in
            guard let rendered = CompanionFile.renderedURL(forCompanion: url) else { return false }
            return !FileManager.default.fileExists(atPath: rendered.path)
        }
    }
}

/// The History grid's date groups.
public enum HistoryGroup: String, CaseIterable, Sendable {
    case today = "Today"
    case yesterday = "Yesterday"
    case thisWeek = "This week"
    case earlier = "Earlier"

    /// Today and yesterday by calendar day; "This week" is the five days
    /// before yesterday, so the group is never empty just because it's Monday.
    public static func group(for date: Date, now: Date, calendar: Calendar = .current) -> HistoryGroup {
        let startOfToday = calendar.startOfDay(for: now)
        if date >= startOfToday { return .today }
        let startOfYesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday)!
        if date >= startOfYesterday { return .yesterday }
        let startOfWeek = calendar.date(byAdding: .day, value: -6, to: startOfToday)!
        if date >= startOfWeek { return .thisWeek }
        return .earlier
    }

    /// Items split into non-empty groups, in display order. Keeps the items' order.
    public static func grouped(_ items: [CaptureItem], now: Date, calendar: Calendar = .current) -> [(HistoryGroup, [CaptureItem])] {
        var buckets: [HistoryGroup: [CaptureItem]] = [:]
        for item in items {
            buckets[group(for: item.capturedAt, now: now, calendar: calendar), default: []].append(item)
        }
        return allCases.compactMap { group in buckets[group].map { (group, $0) } }
    }
}
