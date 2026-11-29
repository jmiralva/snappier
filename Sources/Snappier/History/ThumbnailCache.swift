import AppKit
import ImageIO

/// Small thumbnails for History, made off the main thread from the file on
/// disk and kept in memory until the system needs it back. A thumbnail is
/// tied to the file's modification date, so a re-edited Capture refreshes.
@MainActor
final class ThumbnailCache {
    /// Longest side in pixels: enough for a 2x thumbnail in a ~110 pt cell.
    nonisolated static let maxPixelSize = 280

    private final class Entry {
        let image: CGImage
        let modified: Date
        init(image: CGImage, modified: Date) {
            self.image = image
            self.modified = modified
        }
    }

    private let cache = NSCache<NSURL, Entry>()
    private var loading: Set<URL> = []

    init() {
        cache.countLimit = 300
    }

    /// The cached thumbnail, or nil while one is being made; `onLoad` runs
    /// on the main actor once it is ready.
    func thumbnail(for url: URL, onLoad: @escaping @MainActor () -> Void) -> CGImage? {
        let modified = Self.modificationDate(of: url)
        if let entry = cache.object(forKey: url as NSURL), entry.modified == modified {
            return entry.image
        }
        // A stale entry is still shown until the fresh one arrives.
        let stale = cache.object(forKey: url as NSURL)?.image
        guard !loading.contains(url) else { return stale }
        loading.insert(url)
        Task {
            let image = await Self.makeThumbnail(url: url)
            loading.remove(url)
            if let image {
                cache.setObject(Entry(image: image, modified: modified), forKey: url as NSURL)
            }
            onLoad()
        }
        return stale
    }

    func image(for url: URL) -> CGImage? {
        cache.object(forKey: url as NSURL)?.image
    }

    private nonisolated static func modificationDate(of url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }

    @concurrent
    private nonisolated static func makeThumbnail(url: URL) async -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
