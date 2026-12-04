import Foundation

/// Settings stored in UserDefaults. Each has a default that applies until
/// the person changes it in Settings.
public struct Preferences: @unchecked Sendable {
    public enum Key {
        public static let libraryFolder = "libraryFolder"
        public static let shutterSound = "shutterSound"
        public static let microphoneID = "microphoneID"
        public static let autoDeleteEnabled = "autoDelete.enabled"
        public static let autoDeleteDays = "autoDelete.days"
        public static let sharesUsageData = "analytics.enabled"
    }

    public let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Where Captures are saved. Falls back to `~/Pictures/Snappier` when
    /// unset or set to something that isn't an absolute path.
    public var libraryFolder: URL {
        get {
            guard let path = defaults.string(forKey: Key.libraryFolder), path.hasPrefix("/") else {
                return Library.defaultFolder
            }
            return URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
        }
        nonmutating set {
            let folder = newValue.standardizedFileURL
            if folder.path == Library.defaultFolder.standardizedFileURL.path {
                defaults.removeObject(forKey: Key.libraryFolder)
            } else {
                defaults.set(folder.path, forKey: Key.libraryFolder)
            }
        }
    }

    public var isUsingDefaultLibraryFolder: Bool {
        libraryFolder.path == Library.defaultFolder.standardizedFileURL.path
    }

    /// Play the shutter sound when a Screenshot is taken. On by default.
    public var playsShutterSound: Bool {
        get { defaults.object(forKey: Key.shutterSound) as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: Key.shutterSound) }
    }

    /// The microphone Recordings use when the mic is on. Nil means the
    /// system's default input.
    public var microphoneID: String? {
        get { defaults.string(forKey: Key.microphoneID).flatMap { $0.isEmpty ? nil : $0 } }
        nonmutating set {
            if let newValue, !newValue.isEmpty {
                defaults.set(newValue, forKey: Key.microphoneID)
            } else {
                defaults.removeObject(forKey: Key.microphoneID)
            }
        }
    }

    /// Send anonymous usage counts (see Analytics). On by default.
    public var sharesUsageData: Bool {
        get { defaults.object(forKey: Key.sharesUsageData) as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: Key.sharesUsageData) }
    }

    /// Auto-delete old captures. Off by default.
    public var autoDeleteEnabled: Bool {
        get { defaults.bool(forKey: Key.autoDeleteEnabled) }
        nonmutating set { defaults.set(newValue, forKey: Key.autoDeleteEnabled) }
    }

    /// The auto-delete period in days, 1–365; 7 until changed.
    public var autoDeleteDays: Int {
        get {
            let days = defaults.integer(forKey: Key.autoDeleteDays)
            return days == 0 ? AutoDelete.defaultDays : AutoDelete.clampedDays(days)
        }
        nonmutating set { defaults.set(AutoDelete.clampedDays(newValue), forKey: Key.autoDeleteDays) }
    }

    /// The period in effect, or nil when auto-delete is off.
    public var activeAutoDeleteDays: Int? {
        autoDeleteEnabled ? autoDeleteDays : nil
    }
}
