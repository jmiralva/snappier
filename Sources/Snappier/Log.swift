import os

/// App-wide loggers. Watch them with:
/// `log stream --predicate 'subsystem == "dev.snappier.app"'`
enum Log {
    static let app = Logger(subsystem: "dev.snappier.app", category: "app")
    static let capture = Logger(subsystem: "dev.snappier.app", category: "capture")
}
