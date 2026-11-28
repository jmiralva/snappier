import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let didApplyDefaultLoginItemKey = "didApplyDefaultLoginItem"

    private var statusItemController: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        statusItemController = StatusItemController(onCaptureFullScreen: { [weak self] in
            self?.captureFullScreen()
        })
        applyDefaultLoginItemOnce()
    }

    /// Temporary wiring: captures the display under the cursor and logs the result.
    /// Replaced by CaptureCoordinator in Task 6.
    private func captureFullScreen() {
        guard PermissionGate.ensureScreenRecording() else { return }
        let displayID: CGDirectDisplayID
        if let underCursor = DisplayLocator.displayUnderCursor() {
            displayID = underCursor
        } else {
            displayID = CGMainDisplayID()
            Log.capture.info("No display under the cursor; using the main display \(displayID, privacy: .public)")
        }
        Task {
            do {
                let captured = try await ScreenCapturer().captureDisplay(displayID)
                Log.capture.info("Captured display \(displayID, privacy: .public): \(captured.image.width, privacy: .public)x\(captured.image.height, privacy: .public) px at scale \(Double(captured.scale), privacy: .public)")
            } catch {
                Log.capture.error("Capture failed: \(error.localizedDescription, privacy: .public)")
                if ScreenCapturer.isPermissionError(error) {
                    PermissionGate.showAccessNeededAlert()
                }
            }
        }
    }

    /// Launch at login is on by default: turn it on the first time Snappier runs.
    /// The flag is only recorded on success, so a failed attempt retries next launch.
    private func applyDefaultLoginItemOnce() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: Self.didApplyDefaultLoginItemKey) else { return }
        do {
            try LoginItem.setEnabled(true)
            defaults.set(true, forKey: Self.didApplyDefaultLoginItemKey)
        } catch {
            Log.app.error("Could not turn on launch at login: \(error.localizedDescription, privacy: .public)")
        }
        Log.app.info("Login item status: \(LoginItem.statusName, privacy: .public)")
    }
}
