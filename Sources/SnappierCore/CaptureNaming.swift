import Foundation

public enum CaptureKind: Sendable {
    case screenshot, recording

    public var fileExtension: String {
        switch self {
        case .screenshot: "png"
        case .recording: "mp4"
        }
    }
}

public enum CaptureNaming {
    public static func baseName(for date: Date, timeZone: TimeZone = .current) -> String {
        // A formatter per call: a shared static one is not concurrency-safe.
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "Snappier " + formatter.string(from: date)
    }

    public static func fileName(for date: Date, kind: CaptureKind, timeZone: TimeZone = .current) -> String {
        baseName(for: date, timeZone: timeZone) + "." + kind.fileExtension
    }
}
