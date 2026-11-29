import AppKit
import SnappierCore

/// Runs a screenshot from start to finish: permission, capture, shutter sound,
/// save to the Library, copy to the clipboard, and the confirmation toast.
/// Every capture mode goes through `run`, so only one capture is in progress
/// at a time, alerts included.
@MainActor
final class CaptureCoordinator {
    enum SaveError: LocalizedError {
        case encodingFailed

        var errorDescription: String? {
            switch self {
            case .encodingFailed:
                "The screenshot could not be encoded as a PNG image."
            }
        }
    }

    enum AreaError: LocalizedError {
        case noDisplays
        case cropFailed

        var errorDescription: String? {
            switch self {
            case .noDisplays:
                "No display could be captured."
            case .cropFailed:
                "The Selection could not be cut from the screenshot."
            }
        }
    }

    private let library: Library
    private let capturer: ScreenCapturer
    private let statusItem: NSStatusItem

    /// True from the moment a capture starts until its last alert or toast is shown.
    private(set) var isCapturing = false

    init(library: Library, capturer: ScreenCapturer, statusItem: NSStatusItem) {
        self.library = library
        self.capturer = capturer
        self.statusItem = statusItem
    }

    /// Captures the whole display under the cursor.
    func captureFullScreen() async {
        await run {
            let displayID: CGDirectDisplayID
            if let underCursor = DisplayLocator.displayUnderCursor() {
                displayID = underCursor
            } else {
                displayID = CGMainDisplayID()
                Log.capture.info("No screens found; using the main display \(displayID, privacy: .public)")
            }
            Log.capture.info("Capturing display \(displayID, privacy: .public)")
            return try await capturer.captureDisplay(displayID)
        }
    }

    /// Freezes every display under the Overlay and captures the Selection,
    /// or the whole display on `Space`.
    func captureArea() async {
        await run {
            let started = ContinuousClock.now
            let screens: [(id: CGDirectDisplayID, frame: CGRect)] = NSScreen.screens.compactMap { screen in
                let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
                return number.map { (CGDirectDisplayID($0.uint32Value), screen.frame) }
            }
            let images = try await capturer.captureDisplays(screens.map(\.id))
            let displays = screens.compactMap { screen in
                images[screen.id].map { FrozenDisplay(displayID: screen.id, frame: screen.frame, captured: $0) }
            }
            if displays.count < screens.count {
                Log.capture.error("\(screens.count - displays.count, privacy: .public) display(s) had no image; leaving them out of the Overlay")
            }
            guard !displays.isEmpty else { throw AreaError.noDisplays }
            let frozenMilliseconds = Int((ContinuousClock.now - started) / .milliseconds(1))
            Log.capture.info("Overlay frozen in \(frozenMilliseconds, privacy: .public) ms")

            let outcome = await OverlayController(displays: displays, mode: .area).run()
            switch outcome {
            case .selection(let displayID, let localRect):
                guard let frozen = displays.first(where: { $0.displayID == displayID }) else { return nil }
                let pixels = SelectionGeometry.pixelRect(
                    forLocal: localRect,
                    displayHeight: frozen.frame.height,
                    scale: frozen.captured.scale
                )
                Log.capture.info("Capturing a Selection of \(Int(pixels.width), privacy: .public)x\(Int(pixels.height), privacy: .public) px on display \(displayID, privacy: .public)")
                guard let cropped = frozen.captured.cropped(toPixels: pixels) else { throw AreaError.cropFailed }
                return cropped
            case .wholeDisplay(let displayID):
                Log.capture.info("Capturing the whole display \(displayID, privacy: .public)")
                return displays.first { $0.displayID == displayID }?.captured
            case .window, .cancelled:
                Log.capture.info("Area capture cancelled")
                return nil
            }
        }
    }

    /// The single entry for every capture mode. `stage` returns the captured
    /// image, or `nil` when the user cancelled.
    private func run(_ stage: @MainActor () async throws -> CapturedImage?) async {
        guard !isCapturing else {
            Log.capture.info("Capture ignored: one is already in progress")
            return
        }
        isCapturing = true
        defer { isCapturing = false }

        guard PermissionGate.ensureScreenRecording() else { return }

        let captured: CapturedImage
        do {
            guard let result = try await stage() else { return }
            captured = result
        } catch {
            Log.capture.error("Capture failed: \(error.localizedDescription, privacy: .public)")
            if CaptureErrors.isPermissionError(error) {
                PermissionGate.showAccessNeededAlert()
            } else {
                showFailureAlert(title: "Couldn't take the screenshot", error: error)
            }
            return
        }

        await finish(captured)
    }

    /// Plays the shutter, saves, copies, and confirms with a toast.
    private func finish(_ captured: CapturedImage) async {
        ShutterSound.play()
        do {
            let (url, pngData) = try await Self.encodeAndSave(captured, to: library)
            if Clipboard.copyImage(pngData: pngData) {
                Toast.show("Copied", below: statusItem)
            } else {
                Toast.show("Saved, not copied", below: statusItem)
            }
            Log.capture.info("Saved screenshot (\(captured.image.width, privacy: .public)x\(captured.image.height, privacy: .public) px) to \(url.path, privacy: .public)")
        } catch {
            Log.capture.error("Save failed: \(error.localizedDescription, privacy: .public)")
            showFailureAlert(title: "Couldn't save the screenshot", error: error)
        }
    }

    /// Encodes and writes the PNG off the main actor.
    @concurrent
    private nonisolated static func encodeAndSave(_ captured: CapturedImage, to library: Library) async throws -> (URL, Data) {
        guard let pngData = ImageEncoding.png(from: captured.image, scale: captured.scale) else {
            throw SaveError.encodingFailed
        }
        let url = try library.saveScreenshot(pngData, capturedAt: captured.capturedAt)
        return (url, pngData)
    }

    private func showFailureAlert(title: String, error: Error) {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }
}
