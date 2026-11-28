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

    /// Writes a PNG into the folder, creating the folder if it is missing.
    /// Never overwrites an existing file.
    public func saveScreenshot(_ pngData: Data, capturedAt date: Date) throws -> URL {
        try ensureFolderExists()
        let url = try nextURL(for: date, kind: .screenshot)
        try pngData.write(to: url, options: .withoutOverwriting)
        return url
    }
}
