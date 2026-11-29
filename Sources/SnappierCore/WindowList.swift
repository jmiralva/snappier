import CoreGraphics
import Foundation

/// A capturable on-screen window. `frame` is in AppKit global points.
public struct WindowInfo: Sendable, Equatable {
    public let id: CGWindowID
    public let frame: CGRect
    public let ownerPID: pid_t

    public init(id: CGWindowID, frame: CGRect, ownerPID: pid_t) {
        self.id = id
        self.frame = frame
        self.ownerPID = ownerPID
    }
}

/// Parsing and hit-testing for the window list used by the overlay's Window mode.
public enum WindowList {
    public static let minimumSide: CGFloat = 20

    /// Parses `CGWindowListCopyWindowInfo` output (front to back) into capturable windows,
    /// keeping the input order. Entries missing any required key are skipped.
    public static func parse(
        _ entries: [[String: Any]], primaryHeight: CGFloat, excludingPID: pid_t
    ) -> [WindowInfo] {
        entries.compactMap { entry in
            guard
                let number = entry[String(kCGWindowNumber)] as? Int,
                let pid = entry[String(kCGWindowOwnerPID)] as? Int,
                let layer = entry[String(kCGWindowLayer)] as? Int,
                let alpha = entry[String(kCGWindowAlpha)] as? Double,
                let onscreen = entry[String(kCGWindowIsOnscreen)] as? Bool,
                let sharing = entry[String(kCGWindowSharingState)] as? Int,
                let boundsDict = entry[String(kCGWindowBounds)] as? NSDictionary,
                let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                layer == 0, alpha > 0, onscreen, sharing != 0,
                pid_t(pid) != excludingPID,
                bounds.width >= minimumSide, bounds.height >= minimumSide
            else { return nil }
            return WindowInfo(
                id: CGWindowID(number),
                frame: ScreenGeometry.appKitRect(fromCG: bounds, primaryHeight: primaryHeight),
                ownerPID: pid_t(pid))
        }
    }

    /// The first (frontmost) window whose frame contains `point` (AppKit global points).
    public static func topmost(at point: CGPoint, in windows: [WindowInfo]) -> WindowInfo? {
        windows.first { $0.frame.contains(point) }
    }
}
