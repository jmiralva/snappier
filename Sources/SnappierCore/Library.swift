import Foundation

/// The folder where captures are saved.
public struct Library: Sendable {
    public let folder: URL

    public init(folder: URL = Library.defaultFolder) {
        self.folder = folder
    }

    /// `~/Pictures/Snappier`
    public static var defaultFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Pictures", isDirectory: true)
            .appendingPathComponent("Snappier", isDirectory: true)
    }

    public func ensureFolderExists() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    /// The first unused URL for a capture: the plain name, then " (2)", " (3)", and so on.
    public func nextURL(for date: Date, kind: CaptureKind) throws -> URL {
        let base = CaptureNaming.baseName(for: date)
        let ext = kind.fileExtension
        var url = folder.appendingPathComponent("\(base).\(ext)")
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(base) (\(n)).\(ext)")
            n += 1
        }
        return url
    }

    /// How many names `saveScreenshot` tries before giving up.
    public static let maxSaveAttempts = 20

    /// Writes a PNG into the folder, creating the folder if it is missing.
    /// Never overwrites an existing file. If another capture takes the chosen
    /// name first, retries with the next free " (n)" name, up to
    /// `maxSaveAttempts`, then rethrows.
    public func saveScreenshot(_ pngData: Data, capturedAt date: Date) throws -> URL {
        try ensureFolderExists()
        var attempt = 1
        while true {
            let url = try nextURL(for: date, kind: .screenshot)
            do {
                try pngData.write(to: url, options: .withoutOverwriting)
                return url
            } catch CocoaError.fileWriteFileExists where attempt < Self.maxSaveAttempts {
                attempt += 1
            }
        }
    }

    /// Replaces the Rendered image at `url` (a file this Library saved) in one
    /// atomic step, so a reader never sees a half-written PNG.
    public func replaceRendered(_ pngData: Data, at url: URL) throws {
        try ensureFolderExists()
        try pngData.write(to: url, options: .atomic)
    }
}
