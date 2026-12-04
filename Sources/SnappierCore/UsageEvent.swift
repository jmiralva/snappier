import Foundation

/// Everything Snappier counts when "Share anonymous usage data" is on, and
/// nothing else. Each event is a name and a few fixed words: never a file
/// name, an image, a search term, or anything about the person.
public enum UsageEvent: Equatable, Sendable {
    public enum CaptureType: String, Sendable {
        case screenshot, recording, text
    }

    public enum CaptureMode: String, Sendable {
        case area, window
        case fullScreen = "full_screen"
    }

    /// Snappier launched.
    case appStarted
    /// The first launch that counts usage on this Mac. `existing` is true
    /// when Snappier was already installed before it started counting.
    case installed(existing: Bool)
    /// The first capture or History visit of the day.
    case activeDay
    /// A Screenshot was taken, a Recording started, or text was copied.
    case capture(CaptureType, CaptureMode)
    case historyOpened
    /// Something was typed in History's search, at most once per visit.
    case historySearched

    public var name: String {
        switch self {
        case .appStarted: "app_started"
        case .installed: "installed"
        case .activeDay: "active_day"
        case .capture: "capture"
        case .historyOpened: "history_opened"
        case .historySearched: "history_searched"
        }
    }

    public var properties: [String: String] {
        switch self {
        case .installed(let existing): ["install": existing ? "existing" : "new"]
        case .capture(let type, let mode): ["type": type.rawValue, "mode": mode.rawValue]
        default: [:]
        }
    }
}

/// Remembers which once-only events were sent, so `installed` goes out once
/// per Mac and `activeDay` once per day.
public struct UsageLedger: @unchecked Sendable {
    public enum Key {
        public static let installReported = "analytics.installReported"
        public static let lastActiveDay = "analytics.lastActiveDay"
    }

    public let defaults: UserDefaults
    private let calendar: Calendar

    public init(defaults: UserDefaults = .standard, calendar: Calendar = .current) {
        self.defaults = defaults
        self.calendar = calendar
    }

    /// `installed` the first time it is asked, then nil.
    public func installEvent(existingInstall: Bool) -> UsageEvent? {
        guard !defaults.bool(forKey: Key.installReported) else { return nil }
        defaults.set(true, forKey: Key.installReported)
        return .installed(existing: existingInstall)
    }

    /// `activeDay` the first time it is asked on a given local day, then nil.
    public func activeDayEvent(now: Date = Date()) -> UsageEvent? {
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        let day = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        guard defaults.string(forKey: Key.lastActiveDay) != day else { return nil }
        defaults.set(day, forKey: Key.lastActiveDay)
        return .activeDay
    }
}
