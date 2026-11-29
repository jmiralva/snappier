import AppKit

/// Handing activation back to the app the user was in, after the Overlay or
/// an alert took it.
extension NSRunningApplication {
    /// The frontmost app, or `nil` when that is Snappier itself.
    @MainActor
    static func frontmostOtherThanSnappier() -> NSRunningApplication? {
        let frontmost = NSWorkspace.shared.frontmostApplication
        return frontmost == NSRunningApplication.current ? nil : frontmost
    }

    /// Activates this app cooperatively, the way macOS expects an app that
    /// holds activation to give it away.
    @MainActor
    func reactivate() {
        NSApp.yieldActivation(to: self)
        if !activate(from: .current, options: []) {
            Log.capture.info("Could not reactivate \(self.bundleIdentifier ?? "the previous app", privacy: .public)")
        }
    }
}

extension NSAlert {
    /// Runs the alert above other apps' windows. macOS often refuses to
    /// activate Snappier, and an alert left behind another app's window
    /// would block every capture until someone found it.
    @MainActor
    @discardableResult
    func runModalInFront() -> NSApplication.ModalResponse {
        // Tests driven through the debug bridge can't click a modal alert
        // (it blocks the bridge), so they may preset the answer: 1 or 2.
        if UserDefaults.standard.bool(forKey: DebugBridge.defaultsKey),
           let answer = UserDefaults.standard.string(forKey: "debugAlertAnswer"), let button = Int(answer) {
            Log.app.info("Alert answered by debug setting (\(button, privacy: .public)): \(self.messageText, privacy: .public)")
            return NSApplication.ModalResponse(rawValue: NSApplication.ModalResponse.alertFirstButtonReturn.rawValue + button - 1)
        }
        window.level = .modalPanel
        window.collectionBehavior.insert(.moveToActiveSpace)
        window.orderFrontRegardless()
        return runModal()
    }
}
