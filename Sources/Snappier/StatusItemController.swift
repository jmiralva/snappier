import AppKit
import ServiceManagement

/// Owns Snappier's menu bar item. Clicking it toggles History; right-clicking
/// (or Control-clicking) shows a small menu, so Launch at login and Quit are
/// always reachable.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    let statusItem: NSStatusItem

    var onClick: (@MainActor () -> Void)?
    var onOpenSettings: (@MainActor () -> Void)?
    var onOpenAbout: (@MainActor () -> Void)?
    var onCheckForUpdates: (@MainActor () -> Void)?
    /// Whether "Check for Updates…" is enabled (false while a check runs).
    var canCheckForUpdates: (@MainActor () -> Bool)?
    private let menu = NSMenu()
    private let launchAtLoginItem: NSMenuItem
    private var hasPendingUpdate = false
    private let updatesItem = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "")

    override init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        launchAtLoginItem = NSMenuItem(
            title: "Launch at login",
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        super.init()

        if let button = statusItem.button {
            button.image = MenuBarIcon.make()
            button.target = self
            button.action = #selector(buttonClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "Snappier"
        }

        launchAtLoginItem.target = self
        let quitItem = NSMenuItem(
            title: "Quit Snappier",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        let aboutItem = NSMenuItem(title: "About Snappier", action: #selector(openAbout), keyEquivalent: "")
        aboutItem.target = self
        updatesItem.target = self
        menu.delegate = self
        menu.autoenablesItems = false
        menu.addItem(aboutItem)
        menu.addItem(updatesItem)
        menu.addItem(settingsItem)
        menu.addItem(.separator())
        menu.addItem(launchAtLoginItem)
        menu.addItem(.separator())
        menu.addItem(quitItem)
    }

    @objc private func buttonClicked() {
        let event = NSApp.currentEvent
        let wantsMenu = event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
        if wantsMenu {
            showMenu()
        } else {
            onClick?()
        }
    }

    /// The red stop indicator while a Recording runs.
    func setRecording(_ recording: Bool) {
        statusItem.button?.image = recording ? MenuBarIcon.makeRecording() : MenuBarIcon.make()
        statusItem.button?.toolTip = recording ? "Stop recording" : "Snappier"
    }

    /// Attaching the menu only for this click keeps left clicks for History.
    func showMenu() {
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    /// A scheduled check found an update the person hasn't seen yet: the
    /// menu offers it until they do.
    func setPendingUpdate(version: String?) {
        hasPendingUpdate = version != nil
        updatesItem.title = version.map { "Update to Snappier \($0)…" } ?? "Check for Updates…"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        updatesItem.isEnabled = hasPendingUpdate || canCheckForUpdates?() ?? true
        switch SMAppService.mainApp.status {
        case .enabled:
            launchAtLoginItem.title = "Launch at login"
            launchAtLoginItem.state = .on
        case .requiresApproval:
            launchAtLoginItem.title = "Launch at login (needs approval)…"
            launchAtLoginItem.state = .mixed
        default:
            launchAtLoginItem.title = "Launch at login"
            launchAtLoginItem.state = .off
        }
    }

    @objc private func openSettings() { onOpenSettings?() }

    @objc private func openAbout() { onOpenAbout?() }

    @objc private func checkForUpdates() { onCheckForUpdates?() }

    @objc private func toggleLaunchAtLogin() {
        if SMAppService.mainApp.status == .requiresApproval {
            // Registered, but turned off in System Settings: only the user
            // can approve it there.
            Log.app.info("Launch at login needs approval; opening Login Items settings")
            SMAppService.openSystemSettingsLoginItems()
            return
        }
        let turnOn = !LoginItem.isEnabled
        do {
            try LoginItem.setEnabled(turnOn)
            Log.app.info("Launch at login set to \(turnOn, privacy: .public); status \(LoginItem.statusName, privacy: .public)")
        } catch {
            Log.app.error("Could not set launch at login to \(turnOn, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
        if SMAppService.mainApp.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    func logMenuForDebug() {
        menuNeedsUpdate(menu)
        Log.app.info("Status menu: \(self.menu.items.map { $0.isSeparatorItem ? "—" : "\($0.title) (\($0.state.rawValue))" }.joined(separator: ", "), privacy: .public)")
    }
}
