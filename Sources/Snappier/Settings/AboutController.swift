import AppKit
import SwiftUI

/// A small About window: icon, name, version, credit, and license.
@MainActor
final class AboutController {
    private var panel: NSPanel?

    func open() {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        if !panel.isVisible { panel.center() }
        NSApp.activate()
        panel.orderFrontRegardless()
        panel.makeKey()
        Log.app.info("About opened")
    }

    /// For the debug bridge: moves the window so it can be screenshotted.
    func debugMove(topLeft: NSPoint) {
        panel?.setFrameTopLeftPoint(topLeft)
    }

    private func makePanel() -> NSPanel {
        let panel = AboutPanel(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 300),
            styleMask: [.titled, .closable, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.title = ""
        panel.titlebarAppearsTransparent = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        let hosting = NSHostingController(rootView: AboutView())
        hosting.sizingOptions = [.preferredContentSize]
        panel.contentViewController = hosting
        panel.setContentSize(hosting.sizeThatFits(in: NSSize(width: 300, height: 10_000)))
        return panel
    }
}

private final class AboutPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        orderOut(nil)
    }
}

private struct AboutView: View {
    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "Version \(short) (\(build))"
    }

    var body: some View {
        VStack(spacing: 6) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
            Text("Snappier")
                .font(.title2.weight(.semibold))
            Text(version)
                .font(.callout)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            Text("Screenshots, markup, and short recordings from the menu bar.")
                .font(.callout)
                .multilineTextAlignment(.center)
                .padding(.top, 6)
            Text("Inspired by Zappy.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Text("© 2026 Jorge Mir Alvarez · MIT License")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .padding(.top, 8)
        }
        .padding(.horizontal, 28)
        .padding(.top, 8)
        .padding(.bottom, 22)
        .frame(width: 300)
    }
}
