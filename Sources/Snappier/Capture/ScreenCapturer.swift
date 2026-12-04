import CoreGraphics
import Foundation
import ScreenCaptureKit
import SnappierCore

/// Captures still images with ScreenCaptureKit, at full pixel resolution,
/// without the cursor and without Snappier's own windows.
///
/// ScreenCaptureKit objects never leave this actor: callers pass display and
/// window IDs in and get `CapturedImage`s back. Display captures reuse one
/// cached `SCShareableContent`, so a capture doesn't wait for a fresh fetch;
/// window lookups always fetch fresh content.
actor ScreenCapturer {
    enum CaptureError: LocalizedError {
        case displayNotFound(CGDirectDisplayID)
        case windowNotFound(CGWindowID)
        case noImage

        var errorDescription: String? {
            switch self {
            case .displayNotFound(let id):
                "No shareable display matches display ID \(id)."
            case .windowNotFound(let id):
                "No shareable window matches window ID \(id)."
            case .noImage:
                "The screenshot came back without an image."
            }
        }
    }

    /// The last fetched content, plus Snappier's own application in it.
    private struct CachedContent {
        let content: SCShareableContent
        let ownApplication: SCRunningApplication?

        func display(_ id: CGDirectDisplayID) -> SCDisplay? {
            content.displays.first { $0.displayID == id }
        }
    }

    private var cache: CachedContent?
    /// Bumped by `invalidateContent()`. A fetch that started before an
    /// invalidation is still used by its own capture but isn't cached.
    private var generation = 0
    /// Content `captureDisplays` fetched for its own captures, set only while
    /// it runs. They use it even when it couldn't be cached.
    private var batchContent: CachedContent?

    /// Fetches content ahead of the first capture, but only when Snappier
    /// already has Screen Recording access (otherwise the fetch would fail).
    func warmUp() async {
        guard CGPreflightScreenCaptureAccess() else {
            Log.capture.info("Shareable content warm-up skipped: no Screen Recording access")
            return
        }
        do {
            _ = try await fetchContent(reason: "warm-up")
        } catch {
            Log.capture.error("Shareable content warm-up failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Drops the cached content; the next display capture fetches it again.
    func invalidateContent() {
        cache = nil
        generation += 1
    }

    func captureDisplay(_ id: CGDirectDisplayID) async throws -> CapturedImage {
        let (cached, isFresh) = try await content(containing: id)
        do {
            return try await capture(id, from: cached)
        } catch {
            // Fresh content won't do better on a second try, and a permission
            // error won't go away by refetching.
            guard !isFresh, !CaptureErrors.isPermissionError(error) else { throw error }
            Log.capture.info("Capture from cached content failed, retrying once: \(error.localizedDescription, privacy: .public)")
            invalidateContent()
            return try await capture(id, from: fetchContent(reason: "retry"))
        }
    }

    /// Captures several displays at once, one ScreenCaptureKit capture each.
    /// A display that fails for any reason but permission is left out of the
    /// result. Throws if any display hit a permission error, and throws the
    /// first requested display's error when every display failed.
    func captureDisplays(_ ids: [CGDirectDisplayID]) async throws -> [CGDirectDisplayID: CapturedImage] {
        // Fetch at most once up front, and share that content with the
        // concurrent captures below even when it wasn't cached.
        defer { batchContent = nil }
        if !ids.allSatisfy({ cache?.display($0) != nil }) {
            batchContent = try await fetchContent(reason: cache == nil ? "invalidated" : "missing display")
        }
        let uniqueIDs = ids.reduce(into: [CGDirectDisplayID]()) { result, id in
            if !result.contains(id) { result.append(id) }
        }
        let results = await withTaskGroup(of: (CGDirectDisplayID, Result<CapturedImage, any Error>).self) { group in
            for id in uniqueIDs {
                group.addTask {
                    do {
                        return (id, .success(try await self.captureDisplay(id)))
                    } catch {
                        return (id, .failure(error))
                    }
                }
            }
            var results: [CGDirectDisplayID: Result<CapturedImage, any Error>] = [:]
            for await (id, result) in group {
                results[id] = result
            }
            return results
        }

        var images: [CGDirectDisplayID: CapturedImage] = [:]
        var firstError: (any Error)?
        for id in uniqueIDs {
            switch results[id] {
            case .success(let image):
                images[id] = image
            case .failure(let error):
                if CaptureErrors.isPermissionError(error) { throw error }
                Log.capture.error("Display \(id, privacy: .public) could not be captured; leaving it out: \(error.localizedDescription, privacy: .public)")
                firstError = firstError ?? error
            case nil:
                break
            }
        }
        if images.isEmpty, let firstError { throw firstError }
        return images
    }

    /// The IDs of every window ScreenCaptureKit can capture right now.
    func shareableWindowIDs() async throws -> Set<CGWindowID> {
        Set(try await SCShareableContent.current.windows.map(\.windowID))
    }

    /// Captures one window live: the whole window even where others cover it,
    /// with its drop shadow on a transparent margin, like the system window
    /// screenshot. Always fetches fresh content, since windows come and go.
    func captureWindow(_ id: CGWindowID) async throws -> CapturedImage {
        let content = try await SCShareableContent.current
        guard let window = content.windows.first(where: { $0.windowID == id }) else {
            throw CaptureError.windowNotFound(id)
        }

        let filter = SCContentFilter(desktopIndependentWindow: window)
        let scale = CGFloat(SCShareableContent.info(for: filter).pointPixelScale)

        // Width and height are left at their defaults: the window plus the
        // margin its shadow needs, at full pixel resolution.
        let configuration = SCScreenshotConfiguration()
        configuration.showsCursor = false
        configuration.ignoreShadows = false
        configuration.dynamicRange = .sdr

        let output = try await SCScreenshotManager.captureScreenshot(
            contentFilter: filter,
            configuration: configuration
        )
        guard let image = output.sdrImage else { throw CaptureError.noImage }
        return CapturedImage(image: image, scale: scale, capturedAt: Date())
    }

    // MARK: - Content cache

    /// Content that includes display `id`, and whether it was just fetched.
    private func content(containing id: CGDirectDisplayID) async throws -> (CachedContent, isFresh: Bool) {
        if let batchContent, batchContent.display(id) != nil {
            return (batchContent, true)
        }
        if let cache {
            if cache.display(id) != nil { return (cache, false) }
            return (try await fetchContent(reason: "missing display"), true)
        }
        return (try await fetchContent(reason: "invalidated"), true)
    }

    private func fetchContent(reason: String) async throws -> CachedContent {
        let startedGeneration = generation
        let content = try await SCShareableContent.current
        let ownPID = getpid()
        let ownApplication = content.applications.first { $0.processID == ownPID }
            ?? content.applications.first { $0.bundleIdentifier == AppIdentity.bundleID }
        let fetched = CachedContent(content: content, ownApplication: ownApplication)
        if ownApplication == nil {
            // Snappier is only listed while it has a window on screen (its
            // status item doesn't count). Cached content without it couldn't
            // exclude a menu or toast that appears later, so only the current
            // capture uses it and the next one fetches again.
            Log.capture.debug("Snappier has no shareable windows; content not cached")
        } else if generation == startedGeneration {
            cache = fetched
        }
        Log.capture.info("Shareable content fetched (\(reason, privacy: .public))")
        return fetched
    }

    // MARK: - Capturing

    private func capture(_ id: CGDirectDisplayID, from cached: CachedContent) async throws -> CapturedImage {
        guard let display = cached.display(id) else {
            throw CaptureError.displayNotFound(id)
        }

        let filter = SCContentFilter(
            display: display,
            excludingApplications: cached.ownApplication.map { [$0] } ?? [],
            exceptingWindows: []
        )
        let scale = CGFloat(SCShareableContent.info(for: filter).pointPixelScale)

        // `SCScreenshotConfiguration`, not `SCStreamConfiguration`: on macOS 27
        // `captureImage` leaves out every window's shadow in a display capture,
        // even with `ignoreShadowsDisplay` off, so a light window over another
        // light window loses its edge. `captureScreenshot` keeps the shadows,
        // matching the system screenshot.
        let configuration = SCScreenshotConfiguration()
        configuration.width = Int((CGFloat(display.width) * scale).rounded())
        configuration.height = Int((CGFloat(display.height) * scale).rounded())
        configuration.showsCursor = false
        configuration.ignoreShadows = false
        configuration.dynamicRange = .sdr

        let output = try await SCScreenshotManager.captureScreenshot(
            contentFilter: filter,
            configuration: configuration
        )
        guard let image = output.sdrImage else { throw CaptureError.noImage }
        return CapturedImage(image: image, scale: scale, capturedAt: Date())
    }
}
