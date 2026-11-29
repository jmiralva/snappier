import AppKit

/// A short confirmation shown under the menu bar item, such as "Copied".
/// It never takes focus, activates Snappier, or takes clicks.
@MainActor
enum Toast {
    private static let visibleDuration: Duration = .milliseconds(1200)
    private static let fadeDuration: TimeInterval = 0.2
    private static let gapBelowStatusItem: CGFloat = 6
    private static let screenMargin: CGFloat = 8

    private static var panel: ToastPanel?
    private static var dismissTask: Task<Void, Never>?

    static func show(_ text: String, below statusItem: NSStatusItem) {
        guard let button = statusItem.button, let buttonWindow = button.window else {
            Log.app.error("Toast \(text, privacy: .public) not shown: the status item has no window")
            return
        }
        hide()

        let panel = ToastPanel(text: text)
        let anchor = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        panel.setFrameOrigin(origin(for: panel.frame.size, below: anchor, on: buttonWindow.screen))
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        self.panel = panel
        // VoiceOver reads the toast, which otherwise never takes focus.
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue]
        )

        dismissTask = Task { @MainActor in
            try? await Task.sleep(for: visibleDuration)
            guard !Task.isCancelled else { return }
            fadeOut(panel)
        }
    }

    /// Removes the current toast right away, so a new one replaces it.
    private static func hide() {
        dismissTask?.cancel()
        dismissTask = nil
        panel?.orderOut(nil)
        panel = nil
    }

    private static func fadeOut(_ fading: ToastPanel) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = fadeDuration
            fading.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated {
                fading.orderOut(nil)
                if panel === fading {
                    panel = nil
                    dismissTask = nil
                }
            }
        }
    }

    /// Centered horizontally under `anchor`, kept inside the screen's edges.
    private static func origin(for size: NSSize, below anchor: NSRect, on screen: NSScreen?) -> NSPoint {
        var x = anchor.midX - size.width / 2
        if let frame = screen?.frame {
            x = min(max(x, frame.minX + screenMargin), frame.maxX - size.width - screenMargin)
        }
        return NSPoint(x: x.rounded(), y: (anchor.minY - gapBelowStatusItem - size.height).rounded())
    }
}

/// Borderless, non-activating, click-through panel holding one rounded label.
private final class ToastPanel: NSPanel {
    private static let horizontalPadding: CGFloat = 14
    private static let verticalPadding: CGFloat = 7

    init(text: String) {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        label.textColor = .labelColor
        label.alignment = .center
        label.sizeToFit()

        let size = NSSize(
            width: ceil(label.frame.width) + Self.horizontalPadding * 2,
            height: ceil(label.frame.height) + Self.verticalPadding * 2
        )

        super.init(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = .statusBar
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]

        let content = NSView(frame: NSRect(origin: .zero, size: size))
        label.frame = NSRect(
            x: Self.horizontalPadding,
            y: Self.verticalPadding,
            width: size.width - Self.horizontalPadding * 2,
            height: size.height - Self.verticalPadding * 2
        )
        content.addSubview(label)

        let glass = NSGlassEffectView(frame: NSRect(origin: .zero, size: size))
        glass.cornerRadius = size.height / 2
        glass.contentView = content
        contentView = glass
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
