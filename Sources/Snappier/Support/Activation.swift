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
        window.level = .modalPanel
        window.collectionBehavior.insert(.moveToActiveSpace)
        window.orderFrontRegardless()
        return runModal()
    }
}
