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
    ///
    /// The PNG is written under a hidden temporary name first and then renamed
    /// into place without overwriting, so History never sees a half-written file.
    public func saveScreenshot(_ pngData: Data, capturedAt date: Date) throws -> URL {
        let temp = try temporaryURL(for: .screenshot)
        try pngData.write(to: temp, options: .withoutOverwriting)
        return try moveIntoPlace(temp, capturedAt: date, kind: .screenshot)
    }

    /// A hidden, unique file in the Library folder to write a Capture into
    /// before `moveIntoPlace`. History ignores it.
    public func temporaryURL(for kind: CaptureKind) throws -> URL {
        try ensureFolderExists()
        return folder.appendingPathComponent(".snappier-saving-\(UUID().uuidString).\(kind.fileExtension)")
    }

    /// Renames a finished file (from `temporaryURL`) to its Capture name,
    /// never overwriting: on a clash it takes the next " (n)" name. The
    /// temporary file is gone afterwards either way.
    public func moveIntoPlace(_ temp: URL, capturedAt date: Date, kind: CaptureKind) throws -> URL {
        defer { try? FileManager.default.removeItem(at: temp) }
        var attempt = 1
        while true {
            let url = try nextURL(for: date, kind: kind)
            if renamex_np(temp.path, url.path, UInt32(RENAME_EXCL)) == 0 {
                return url
            }
            let code = errno
            guard code == EEXIST, attempt < Self.maxSaveAttempts else {
                throw CocoaError(code == EEXIST ? .fileWriteFileExists : .fileWriteUnknown,
                                 userInfo: [NSFilePathErrorKey: url.path,
                                            NSUnderlyingErrorKey: POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)])
            }
            attempt += 1
        }
    }

    /// Moves a Capture and its Companion file to the Trash.
    /// `trash` is replaceable so tests don't fill the real Trash.
    public func moveToTrash(
        _ url: URL,
        using trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    ) throws {
        try trash(url)
        let companion = CompanionFile.url(for: url)
        if FileManager.default.fileExists(atPath: companion.path) {
            try? trash(companion)
        }
    }

    /// Replaces the Rendered image at `url` (a file this Library saved) in one
    /// atomic step, so a reader never sees a half-written PNG.
    public func replaceRendered(_ pngData: Data, at url: URL) throws {
        try ensureFolderExists()
        try pngData.write(to: url, options: .atomic)
    }
}
