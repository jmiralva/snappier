import AppKit

/// Owns Snappier's menu bar item and its menu.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    let statusItem: NSStatusItem

    private let onCaptureFullScreen: @MainActor () -> Void
    private let launchAtLoginItem: NSMenuItem

    init(onCaptureFullScreen: @escaping @MainActor () -> Void) {
        self.onCaptureFullScreen = onCaptureFullScreen
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        launchAtLoginItem = NSMenuItem(
            title: "Launch at login",
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        super.init()

        statusItem.button?.image = MenuBarIcon.make()

        let captureItem = NSMenuItem(
            title: "Capture full screen",
            action: #selector(captureFullScreen),
            keyEquivalent: ""
        )
        captureItem.target = self
        launchAtLoginItem.target = self

        let quitItem = NSMenuItem(
            title: "Quit Snappier",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )

        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(captureItem)
        menu.addItem(.separator())
        menu.addItem(launchAtLoginItem)
        menu.addItem(.separator())
        menu.addItem(quitItem)
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        launchAtLoginItem.state = LoginItem.isEnabled ? .on : .off
    }

    @objc private func captureFullScreen() {
        onCaptureFullScreen()
    }

    @objc private func toggleLaunchAtLogin() {
        let turnOn = !LoginItem.isEnabled
        do {
            try LoginItem.setEnabled(turnOn)
            Log.app.info("Launch at login set to \(turnOn, privacy: .public); status \(LoginItem.statusName, privacy: .public)")
        } catch {
            Log.app.error("Could not set launch at login to \(turnOn, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }
}
