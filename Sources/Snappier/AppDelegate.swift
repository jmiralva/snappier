import AppKit
import SnappierCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let didApplyDefaultLoginItemKey = "didApplyDefaultLoginItem"

    private var statusItemController: StatusItemController?
    private var captureCoordinator: CaptureCoordinator?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if Bundle.main.url(forResource: "KeyboardShortcuts_KeyboardShortcuts", withExtension: "bundle") == nil {
            Log.app.error("KeyboardShortcuts resource bundle missing from Contents/Resources")
        }
        let onCaptureArea: @MainActor () -> Void = { Log.app.info("Capture area requested") }
        let onCaptureWindow: @MainActor () -> Void = { Log.app.info("Capture window requested") }
        let statusItemController = StatusItemController(
            onCaptureArea: onCaptureArea,
            onCaptureWindow: onCaptureWindow,
            onCaptureFullScreen: { [weak self] in
                guard let coordinator = self?.captureCoordinator else { return }
                Task { await coordinator.captureFullScreen() }
            }
        )
        Shortcuts.install(onCaptureArea: onCaptureArea, onCaptureWindow: onCaptureWindow)
        self.statusItemController = statusItemController
        captureCoordinator = CaptureCoordinator(
            library: Library(),
            capturer: ScreenCapturer(),
            statusItem: statusItemController.statusItem
        )
        applyDefaultLoginItemOnce()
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
