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
