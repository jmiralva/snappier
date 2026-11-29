import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Puts captures on the general pasteboard.
@MainActor
enum Clipboard {
    /// Holds the current lazy TIFF provider until the next copy replaces it.
    private static var tiffProvider: TIFFProvider?

    /// Copies a PNG to the general pasteboard. PNG is written right away; TIFF
    /// is only promised, and built if an app asks for it (a 6K capture's TIFF
    /// is about 80 MB). Returns `false` if the pasteboard rejected the write.
    @discardableResult
    static func copyImage(pngData: Data) -> Bool {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()

        let provider = TIFFProvider(pngData: pngData)
        let item = NSPasteboardItem()
        item.setData(pngData, forType: .png)
        item.setDataProvider(provider, forTypes: [.tiff])
        tiffProvider = provider

        let didWrite = pasteboard.writeObjects([item])
        if !didWrite {
            Log.capture.error("Could not write the screenshot to the clipboard")
        }
        return didWrite
    }

    /// Copies plain text (recognized text).
    @discardableResult
    static func copyText(_ text: String) -> Bool {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        tiffProvider = nil
        return pasteboard.setString(text, forType: .string)
    }

    /// Copies a file (a Recording) so apps that take files can paste it.
    @discardableResult
    static func copyFile(_ url: URL) -> Bool {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        tiffProvider = nil
        return pasteboard.writeObjects([url as NSURL])
    }

    /// Another app took the pasteboard: the TIFF promise can't be asked for
    /// any more, so let its PNG go.
    fileprivate static func providerFinished(_ provider: TIFFProvider) {
        if tiffProvider === provider { tiffProvider = nil }
    }

    /// Whether `imageData()` would find something, without reading it.
    static var hasImage: Bool {
        let pasteboard = NSPasteboard.general
        if pasteboard.availableType(from: [.png, .tiff]) != nil { return true }
        return pasteboard.canReadObject(forClasses: [NSURL.self], options: [
            .urlReadingFileURLsOnly: true,
            .urlReadingContentsConformToTypes: [UTType.image.identifier],
        ])
    }

    /// The image on the clipboard, as PNG or TIFF data, or the first image
    /// file copied in Finder. Nil when there is no image.
    static func imageData() -> Data? {
        let pasteboard = NSPasteboard.general
        for type in [NSPasteboard.PasteboardType.png, .tiff] {
            if let data = pasteboard.data(forType: type) { return data }
        }
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true,
            .urlReadingContentsConformToTypes: [UTType.image.identifier],
        ]
        if let url = (pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL])?.first {
            return try? Data(contentsOf: url)
        }
        return nil
    }
}

/// Converts the PNG to TIFF on demand, keeping its color profile and DPI.
fileprivate final class TIFFProvider: NSObject, NSPasteboardItemDataProvider, Sendable {
    private let pngData: Data

    init(pngData: Data) {
        self.pngData = pngData
    }

    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        guard type == .tiff, let tiffData = Self.tiff(from: pngData) else { return }
        item.setData(tiffData, forType: .tiff)
    }

    func pasteboardFinishedWithDataProvider(_ pasteboard: NSPasteboard) {
        Task { @MainActor in Clipboard.providerFinished(self) }
    }

    private static func tiff(from pngData: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(pngData as CFData, nil) else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, UTType.tiff.identifier as CFString, 1, nil
        ) else { return nil }
        CGImageDestinationAddImageFromSource(destination, source, 0, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
