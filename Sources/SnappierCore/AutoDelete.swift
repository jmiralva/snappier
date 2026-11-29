import Foundation

/// Optional cleanup of old Captures: Snappier-named files older than the
/// period move to the Trash, unless they're Kept.
public enum AutoDelete {
    /// The periods offered in Settings, in days. Anything else is Custom.
    public static let presetDays = [1, 7, 30]
    /// What turning auto-delete on preselects.
    public static let defaultDays = 7
    public static let customRange = 1...365

    /// Keeps a custom period within 1–365 days.
    public static func clampedDays(_ days: Int) -> Int {
        min(max(days, customRange.lowerBound), customRange.upperBound)
    }

    /// The moment before which Captures are past the period.
    public static func cutoff(days: Int, now: Date) -> Date {
        now.addingTimeInterval(-Double(clampedDays(days)) * 24 * 3600)
    }

    /// The Captures to move to the Trash: taken before the cutoff (by the
    /// time in their name, so re-editing doesn't reset it), and not Kept.
    /// `items` only ever holds Snappier-named files, so nothing else in the
    /// Library folder can be picked.
    public static func expired(
        _ items: [CaptureItem],
        days: Int,
        now: Date,
        isKept: (URL) -> Bool
    ) -> [CaptureItem] {
        let cutoff = cutoff(days: days, now: now)
        return items.filter { $0.capturedAt < cutoff && !isKept($0.url) }
    }

    /// "1 day", "7 days".
    public static func periodText(days: Int) -> String {
        days == 1 ? "1 day" : "\(days) days"
    }
}

/// Whether a Capture is Kept (never auto-deleted). Stored as an extended
/// attribute on the file, so it follows the file through renames and moves.
public enum KeptMarker {
    static let attributeName = "dev.snappier.kept"

    public static func isKept(_ url: URL) -> Bool {
        url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return false }
            return getxattr(path, attributeName, nil, 0, 0, 0) >= 0
        }
    }

    public static func setKept(_ kept: Bool, for url: URL) throws {
        let result: Int32 = url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return -1 }
            if kept {
                let value: [UInt8] = [49] // "1"
                return setxattr(path, attributeName, value, value.count, 0, 0)
            } else {
                let removed = removexattr(path, attributeName, 0)
                return removed == 0 || errno == ENOATTR ? 0 : removed
            }
        }
        if result != 0 {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }
}
