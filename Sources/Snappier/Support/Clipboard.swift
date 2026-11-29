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
}

/// Converts the PNG to TIFF on demand, keeping its color profile and DPI.
private final class TIFFProvider: NSObject, NSPasteboardItemDataProvider, Sendable {
    private let pngData: Data

    init(pngData: Data) {
        self.pngData = pngData
    }

    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        guard type == .tiff, let tiffData = Self.tiff(from: pngData) else { return }
        item.setData(tiffData, forType: .tiff)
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
