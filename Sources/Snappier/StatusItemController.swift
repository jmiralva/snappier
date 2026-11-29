import AppKit
@preconcurrency import KeyboardShortcuts

/// Owns Snappier's menu bar item and its menu.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    let statusItem: NSStatusItem

    private let onCaptureArea: @MainActor () -> Void
    private let onCaptureWindow: @MainActor () -> Void
    private let onCaptureFullScreen: @MainActor () -> Void
    private let launchAtLoginItem: NSMenuItem

    init(
        onCaptureArea: @escaping @MainActor () -> Void,
        onCaptureWindow: @escaping @MainActor () -> Void,
        onCaptureFullScreen: @escaping @MainActor () -> Void
    ) {
        self.onCaptureArea = onCaptureArea
        self.onCaptureWindow = onCaptureWindow
        self.onCaptureFullScreen = onCaptureFullScreen
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        launchAtLoginItem = NSMenuItem(
            title: "Launch at login",
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        super.init()

        statusItem.button?.image = MenuBarIcon.make()

        let areaItem = NSMenuItem(
            title: "Capture area",
            action: #selector(captureArea),
            keyEquivalent: ""
        )
        areaItem.target = self
        areaItem.setShortcut(for: .captureArea)

        let windowItem = NSMenuItem(
            title: "Capture window",
            action: #selector(captureWindow),
            keyEquivalent: ""
        )
        windowItem.target = self
        windowItem.setShortcut(for: .captureWindow)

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
        menu.addItem(areaItem)
        menu.addItem(windowItem)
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

    @objc private func captureArea() {
        onCaptureArea()
    }

    @objc private func captureWindow() {
        onCaptureWindow()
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
