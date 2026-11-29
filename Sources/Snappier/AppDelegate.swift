import AppKit
import SnappierCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let didApplyDefaultLoginItemKey = "didApplyDefaultLoginItem"

    private let capturer = ScreenCapturer()
    private var statusItemController: StatusItemController?
    private var captureCoordinator: CaptureCoordinator?
    private var debugBridge: DebugBridge?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if Bundle.main.url(forResource: "KeyboardShortcuts_KeyboardShortcuts", withExtension: "bundle") == nil {
            Log.app.error("KeyboardShortcuts resource bundle missing from Contents/Resources")
        }
        let onCaptureFullScreen: @MainActor () -> Void = { [weak self] in
            guard let coordinator = self?.captureCoordinator else { return }
            Task { await coordinator.captureFullScreen() }
        }
        let onCaptureArea: @MainActor () -> Void = { [weak self] in
            guard let coordinator = self?.captureCoordinator else { return }
            Task { await coordinator.captureArea() }
        }
        let onCaptureWindow: @MainActor () -> Void = { [weak self] in
            guard let coordinator = self?.captureCoordinator else { return }
            Task { await coordinator.captureWindow() }
        }
        let statusItemController = StatusItemController(
            onCaptureArea: onCaptureArea,
            onCaptureWindow: onCaptureWindow,
            onCaptureFullScreen: onCaptureFullScreen
        )
        Shortcuts.install(onCaptureArea: onCaptureArea, onCaptureWindow: onCaptureWindow)
        self.statusItemController = statusItemController
        captureCoordinator = CaptureCoordinator(
            library: Library(),
            capturer: capturer,
            statusItem: statusItemController.statusItem
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenParametersDidChange),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        debugBridge = DebugBridge(handlers: [
            "captureArea": { _ in onCaptureArea() },
            "captureWindow": { _ in onCaptureWindow() },
            "captureFullScreen": { _ in onCaptureFullScreen() },
            "edit": { [weak self] info in
                guard let path = info["path"], let coordinator = self?.captureCoordinator else { return }
                Task { await coordinator.editExisting(URL(fileURLWithPath: path)) }
            },
        ])
        debugBridge?.startIfEnabled()
        applyDefaultLoginItemOnce()
        Task { [capturer] in await capturer.warmUp() }
    }

    /// Displays were added, removed, or rearranged: the cached shareable
    /// content may no longer match them.
    @objc private func screenParametersDidChange(_ notification: Notification) {
        Log.capture.info("Screen parameters changed; invalidating shareable content")
        Task { [capturer] in await capturer.invalidateContent() }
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
