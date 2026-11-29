import os

/// App-wide loggers. Watch them with:
/// `log stream --predicate 'subsystem == "dev.snappier.app"'`
enum Log {
    static let app = Logger(subsystem: AppIdentity.bundleID, category: "app")
    static let capture = Logger(subsystem: AppIdentity.bundleID, category: "capture")
    static let editor = Logger(subsystem: AppIdentity.bundleID, category: "editor")
    static let history = Logger(subsystem: AppIdentity.bundleID, category: "history")
}
