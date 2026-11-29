import AppKit

/// A borderless panel covering one display, menu bar and Dock included,
/// that shows that display's frozen image through an `OverlayView`.
///
/// It is a non-activating panel: it takes the keyboard without asking macOS
/// to activate Snappier, which macOS may decline (it does after a click in
/// the status menu). The app the user was in stays frontmost throughout.
final class OverlayWindow: NSPanel {
    let overlayView: OverlayView

    var displayID: CGDirectDisplayID { overlayView.frozen.displayID }

    init(frozen: FrozenDisplay, mode: OverlayMode, delegate: OverlayViewDelegate) {
        overlayView = OverlayView(frozen: frozen, mode: mode)
        super.init(contentRect: frozen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        overlayView.delegate = delegate

        level = .screenSaver
        becomesKeyOnlyIfNeeded = false
        // Panels hide when their app deactivates; the Overlay must stay up
        // until it closes itself.
        hidesOnDeactivate = false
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
