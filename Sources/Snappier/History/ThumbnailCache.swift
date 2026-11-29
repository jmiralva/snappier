import AppKit
import AVFoundation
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
        /// Recordings only: length in seconds.
        let duration: Double?
        init(image: CGImage, modified: Date, duration: Double?) {
            self.image = image
            self.modified = modified
            self.duration = duration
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
            let isRecording = url.pathExtension.lowercased() == "mp4"
            let made = isRecording ? await Self.makeVideoThumbnail(url: url) : await Self.makeThumbnail(url: url).map { ($0, nil) }
            loading.remove(url)
            if let made {
                cache.setObject(Entry(image: made.0, modified: modified, duration: made.1), forKey: url as NSURL)
            }
            onLoad()
        }
        return stale
    }

    func image(for url: URL) -> CGImage? {
        cache.object(forKey: url as NSURL)?.image
    }

    /// A Recording's length, once its thumbnail is made.
    func duration(for url: URL) -> Double? {
        cache.object(forKey: url as NSURL)?.duration
    }

    /// The first frame and the length of an MP4.
    @concurrent
    private nonisolated static func makeVideoThumbnail(url: URL) async -> (CGImage, Double?)? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixelSize, height: maxPixelSize)
        let duration = try? await asset.load(.duration).seconds
        guard let frame = try? await generator.image(at: CMTime(value: 1, timescale: 10)).image else { return nil }
        return (frame, duration.flatMap { $0.isFinite ? $0 : nil })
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
