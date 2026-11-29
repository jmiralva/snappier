import CoreGraphics
import Foundation

/// The hidden file next to a Screenshot that keeps its Original and
/// Annotations, so they can be edited again later.
///
/// Stored as a binary property list beside the Rendered image:
/// `Snappier 2026-11-29 at 10.00.00.png` →
/// `.Snappier 2026-11-29 at 10.00.00.png.snappier`. The leading dot hides it
/// in Finder; the full PNG name keeps the pairing unambiguous.
public struct CompanionFile: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    public static let fileExtension = "snappier"

    public var version: Int
    /// The Original, as PNG.
    public var originalPNG: Data
    public var scale: Double
    public var annotations: [Annotation]
    /// The Crop in Original pixels, or nil for the whole image.
    public var crop: CGRect?

    public init(originalPNG: Data, scale: Double, annotations: [Annotation], crop: CGRect? = nil) {
        self.version = Self.currentVersion
        self.originalPNG = originalPNG
        self.scale = scale
        self.annotations = annotations
        self.crop = crop
    }

    /// Where the Companion file for `renderedURL` lives.
    public static func url(for renderedURL: URL) -> URL {
        renderedURL.deletingLastPathComponent()
            .appendingPathComponent(".\(renderedURL.lastPathComponent).\(fileExtension)")
    }

    /// The Rendered image a Companion file belongs to, or nil if `url` isn't one.
    public static func renderedURL(forCompanion url: URL) -> URL? {
        let name = url.lastPathComponent
        let suffix = ".\(fileExtension)"
        guard name.hasPrefix("."), name.hasSuffix(suffix), name.count > suffix.count + 1 else { return nil }
        let rendered = String(name.dropFirst().dropLast(suffix.count))
        return url.deletingLastPathComponent().appendingPathComponent(rendered)
    }

    public func encoded() throws -> Data {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> CompanionFile {
        try PropertyListDecoder().decode(CompanionFile.self, from: data)
    }

    /// Writes atomically, replacing any older Companion file.
    public func write(for renderedURL: URL) throws {
        try encoded().write(to: Self.url(for: renderedURL), options: .atomic)
    }

    /// The Companion file for `renderedURL`, or nil if there is none.
    public static func read(for renderedURL: URL) throws -> CompanionFile? {
        let url = url(for: renderedURL)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try decode(Data(contentsOf: url))
    }
}
