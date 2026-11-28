import AppKit
import SnappierCore

/// Runs a screenshot from start to finish: permission, capture, shutter sound,
/// save to the Library, copy to the clipboard, and the "Copied" toast.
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

    private nonisolated static let maxSaveAttempts = 5

    private let library: Library
    private let capturer: ScreenCapturer
    private let statusItem: NSStatusItem

    init(library: Library, capturer: ScreenCapturer, statusItem: NSStatusItem) {
        self.library = library
        self.capturer = capturer
        self.statusItem = statusItem
    }

    func captureFullScreen() async {
        guard PermissionGate.ensureScreenRecording() else { return }
        let displayID: CGDirectDisplayID
        if let underCursor = DisplayLocator.displayUnderCursor() {
            displayID = underCursor
        } else {
            displayID = CGMainDisplayID()
            Log.capture.info("No display under the cursor; using the main display \(displayID, privacy: .public)")
        }

        let captured: CapturedImage
        do {
            captured = try await capturer.captureDisplay(displayID)
        } catch {
            Log.capture.error("Capture failed: \(error.localizedDescription, privacy: .public)")
            if ScreenCapturer.isPermissionError(error) {
                PermissionGate.showAccessNeededAlert()
            } else {
                showFailureAlert(title: "Couldn't take the screenshot", error: error)
            }
            return
        }

        ShutterSound.play()
        do {
            let (url, pngData) = try await Self.encodeAndSave(captured, to: library)
            Clipboard.copyImage(pngData: pngData)
            Toast.show("Copied", below: statusItem)
            Log.capture.info("Saved screenshot of display \(displayID, privacy: .public) (\(captured.image.width, privacy: .public)x\(captured.image.height, privacy: .public) px) to \(url.path, privacy: .public)")
        } catch {
            Log.capture.error("Save failed: \(error.localizedDescription, privacy: .public)")
            showFailureAlert(title: "Couldn't save the screenshot", error: error)
        }
    }

    /// Encodes and writes the PNG off the main actor. Retries when a capture
    /// saved at the same moment took the chosen name first; the Library then
    /// picks the next " (n)" name.
    @concurrent
    private nonisolated static func encodeAndSave(_ captured: CapturedImage, to library: Library) async throws -> (URL, Data) {
        guard let pngData = ImageEncoding.png(from: captured.image, scale: captured.scale) else {
            throw SaveError.encodingFailed
        }
        var attempt = 1
        while true {
            do {
                let url = try library.saveScreenshot(pngData, capturedAt: captured.capturedAt)
                return (url, pngData)
            } catch CocoaError.fileWriteFileExists where attempt < maxSaveAttempts {
                attempt += 1
            }
        }
    }

    private func showFailureAlert(title: String, error: Error) {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }
}
