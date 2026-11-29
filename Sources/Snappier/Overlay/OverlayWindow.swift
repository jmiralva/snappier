import AppKit

/// A borderless window covering one display, menu bar and Dock included,
/// that shows that display's frozen image through an `OverlayView`.
///
/// It is a non-activating panel: it takes keys and clicks even when macOS
/// declines to activate Snappier (it does for Captures started from the
/// menu bar or History rather than a hotkey).
final class OverlayWindow: NSPanel {
    let overlayView: OverlayView

    var displayID: CGDirectDisplayID { overlayView.frozen.displayID }

    init(frozen: FrozenDisplay, mode: OverlayMode, delegate: OverlayViewDelegate) {
        overlayView = OverlayView(frozen: frozen, mode: mode)
        super.init(contentRect: frozen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        overlayView.delegate = delegate
        becomesKeyOnlyIfNeeded = false
        hidesOnDeactivate = false

        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isReleasedWhenClosed = false
        animationBehavior = .none
        isOpaque = true
        backgroundColor = .black
        hasShadow = false
        isMovable = false
        acceptsMouseMovedEvents = true

        contentView = overlayView
        initialFirstResponder = overlayView
        makeFirstResponder(overlayView)
        setFrame(frozen.frame, display: false)
    }

    override var canBecomeKey: Bool { true }

    /// The window must cover its whole display, menu bar area included.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}
