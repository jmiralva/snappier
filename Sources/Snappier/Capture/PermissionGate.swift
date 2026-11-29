import AppKit
import CoreGraphics

/// Decides whether a capture may proceed, given the Screen Recording permission.
/// The first denied attempt shows only the system prompt; later ones show
/// Snappier's own alert pointing at System Settings.
@MainActor
enum PermissionGate {
    private static let didRequestScreenRecordingKey = "didRequestScreenRecording"
    private static let settingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
    )

    /// Returns `true` when Snappier already has Screen Recording access.
    static func ensureScreenRecording() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }

        let defaults = UserDefaults.standard
        if defaults.object(forKey: didRequestScreenRecordingKey) == nil {
            defaults.set(true, forKey: didRequestScreenRecordingKey)
            _ = CGRequestScreenCaptureAccess()
            return false
        }

        // macOS won't prompt again, but asking puts Snappier back in System
        // Settings' list if its entry was removed there.
        _ = CGRequestScreenCaptureAccess()
        showAccessNeededAlert()
        return false
    }

    static func showAccessNeededAlert() {
        let previousApp = NSRunningApplication.frontmostOtherThanSnappier()
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Snappier needs Screen Recording access"
        alert.informativeText = "Turn on Snappier in System Settings → Privacy & Security → Screen & System Audio Recording. macOS will ask to quit and reopen Snappier."
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Not now")
        if alert.runModalInFront() == .alertFirstButtonReturn, let settingsURL, NSWorkspace.shared.open(settingsURL) {
            // System Settings stays in front.
            return
        }
        previousApp?.reactivate()
    }
}
