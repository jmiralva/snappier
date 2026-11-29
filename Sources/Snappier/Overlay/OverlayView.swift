import AppKit
import QuartzCore
import SnappierCore

/// Receives what the user does in one display's Overlay.
@MainActor
protocol OverlayViewDelegate: AnyObject {
    /// A drag ended with a large enough Selection, in display-local points.
    func overlayView(_ view: OverlayView, didSelect localRect: CGRect)
    /// `Space` in Area mode.
    func overlayViewDidRequestWholeDisplay(_ view: OverlayView)
    /// `Esc` or a right-click.
    func overlayViewDidCancel(_ view: OverlayView)
    /// A drag began in this view. Only this view shows the magnifier until
    /// the drag ends.
    func overlayViewDidBeginDrag(_ view: OverlayView)
    /// The drag that began in this view ended without closing the Overlay.
    func overlayViewDidEndDrag(_ view: OverlayView)
    /// Window mode: the cursor moved, with or without the button down.
    func overlayViewDidMoveCursor(_ view: OverlayView)
    /// Window mode: a click ended in this view.
    func overlayViewDidClick(_ view: OverlayView)
    /// `S`, `V`, or `M`: switch between Screenshot and Recording, or toggle the mic.
    func overlayView(_ view: OverlayView, perform action: OverlayAction)
}

/// Shows one display's frozen image, dimmed except for the Selection (Area)
/// or the hovered window (Window), and turns mouse and key events into
/// Selections or clicks. Its coordinates are display-local points with a
/// bottom-left origin, because its window exactly covers the display.
final class OverlayView: NSView {
    private static let dimColor = NSColor.black.withAlphaComponent(0.4).cgColor
    private static let selectionBorderWidth: CGFloat = 1
    private static let windowBorderWidth: CGFloat = 1.5
    /// From the cursor to the magnifier's nearest corner, on each axis.
    private static let magnifierOffset: CGFloat = 16
    /// From the magnifier's bottom to the readout's top.
    private static let readoutGap: CGFloat = 6

    private enum KeyCode {
        static let escape: UInt16 = 53
    }

    let frozen: FrozenDisplay
    weak var delegate: OverlayViewDelegate?

    private let mode: OverlayMode
    private let imageLayer = CALayer()
    private let dimLayer = CAShapeLayer()
    private let borderLayer = CAShapeLayer()
    private let magnifierLayer: MagnifierLayer
    private let readoutLayer: SizeReadoutLayer
    private let pillLayer = OverlayPillLayer()

    /// The mode pill's content: "Screenshot", or "Recording" with the mic
    /// state. `nil` hides it (Window and Text capture have no modes).
    var pill: OverlayPillLayer.Content? {
        didSet {
            guard pill != oldValue else { return }
            pillLayer.content = pill
            updatePaths()
        }
    }

    /// Where the current drag began, clamped to the view. `nil` outside a drag.
    private var dragStart: CGPoint?
    /// The Selection being dragged. `nil` when there is none.
    private var selection: CGRect?
    /// Window mode: set by `mouseDown`, so only a click that began here counts.
    private var isClickPending = false

    /// Window mode: the hovered window's frame in AppKit global points, or
    /// `nil`. A window spanning several displays is set on each of their views.
    var hoveredWindowFrame: CGRect? {
        didSet {
            guard hoveredWindowFrame != oldValue else { return }
            updatePaths()
        }
    }

    /// Set while a drag that began on another display is in progress, so
    /// this view shows no magnifier then.
    var isMagnifierSuppressed = false {
        didSet {
            guard isMagnifierSuppressed != oldValue else { return }
            if isMagnifierSuppressed {
                hideMagnifier()
            } else {
                updateMagnifierFromMouseLocation()
            }
        }
    }

    init(frozen: FrozenDisplay, mode: OverlayMode) {
        self.frozen = frozen
        self.mode = mode
        magnifierLayer = MagnifierLayer(scale: frozen.captured.scale)
        readoutLayer = SizeReadoutLayer(scale: frozen.captured.scale)
        super.init(frame: CGRect(origin: .zero, size: frozen.frame.size))
        wantsLayer = true
        layerContentsRedrawPolicy = .never

        let scale = frozen.captured.scale
        imageLayer.contents = frozen.captured.image
        imageLayer.contentsScale = scale
        imageLayer.contentsGravity = .resize

        dimLayer.fillColor = Self.dimColor
        dimLayer.fillRule = .evenOdd
        dimLayer.contentsScale = scale

        borderLayer.fillColor = nil
        borderLayer.strokeColor = Theme.accent.cgColor
        borderLayer.lineWidth = borderWidth
        borderLayer.contentsScale = scale

        // The magnifier group starts hidden; it shows once the cursor is known
        // to be over this display.
        magnifierLayer.isHidden = true
        readoutLayer.isHidden = true

        pillLayer.contentsScale = scale
        pillLayer.isHidden = true
        for sublayer in [imageLayer, dimLayer, borderLayer, pillLayer, magnifierLayer, readoutLayer] {
            layer?.addSublayer(sublayer)
        }
        layoutLayers()

        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.cursorUpdate, .mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    private var isAreaMode: Bool {
        if case .area = mode { true } else { false }
    }

    /// Crosshair in Area mode, arrow in Window mode.
    var cursor: NSCursor { isAreaMode ? .crosshair : .arrow }

    private var borderWidth: CGFloat { isAreaMode ? Self.selectionBorderWidth : Self.windowBorderWidth }

    // MARK: - Layers

    override func layout() {
        super.layout()
        layoutLayers()
    }

    private func layoutLayers() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for sublayer in [imageLayer, dimLayer, borderLayer] {
            sublayer.frame = bounds
        }
        updatePathsWithoutAnimation()
        CATransaction.commit()
    }

    /// Redraws the dim (with a hole for the Selection or the hovered window)
    /// and its border.
    private func updatePaths() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        updatePathsWithoutAnimation()
        CATransaction.commit()
    }

    private func updatePathsWithoutAnimation() {
        guard isAreaMode else {
            updateWindowPathsWithoutAnimation()
            return
        }
        let dimPath = CGMutablePath()
        dimPath.addRect(bounds)
        if let selection, !selection.isEmpty {
            dimPath.addRect(selection)
            // The stroke is centered on its path, so outset by half its width
            // to draw the border just outside the Selection.
            let outset = Self.selectionBorderWidth / 2
            borderLayer.path = CGPath(rect: selection.insetBy(dx: -outset, dy: -outset), transform: nil)
        } else {
            borderLayer.path = nil
        }
        dimLayer.path = dimPath
        placePill()
    }

    /// Above the Selection while dragging, otherwise near the top of the display.
    private func placePill() {
        guard pill != nil else {
            pillLayer.isHidden = true
            return
        }
        pillLayer.isHidden = false
        let size = pillLayer.preferredFrameSize()
        var origin: CGPoint
        if let selection, !selection.isEmpty {
            origin = CGPoint(x: selection.midX - size.width / 2, y: selection.maxY + 10)
            if origin.y + size.height > bounds.maxY - 4 {
                // No room above: tuck it inside the top edge.
                origin.y = selection.maxY - size.height - 10
            }
        } else {
            origin = CGPoint(x: bounds.midX - size.width / 2, y: bounds.maxY - size.height - 48)
        }
        origin.x = min(max(origin.x, bounds.minX + 8), bounds.maxX - size.width - 8)
        pillLayer.frame = CGRect(origin: origin, size: size).integral
    }

    /// Window mode: cuts this display's part of the hovered window out of the
    /// dim and borders it. The border runs just outside the whole window, so
    /// on a window spanning two displays each shows its own sides of it.
    private func updateWindowPathsWithoutAnimation() {
        let dimPath = CGMutablePath()
        dimPath.addRect(bounds)
        borderLayer.path = nil
        if let hoveredWindowFrame {
            let local = hoveredWindowFrame.offsetBy(dx: -frozen.frame.minX, dy: -frozen.frame.minY)
            let hole = local.intersection(bounds)
            if !hole.isNull, !hole.isEmpty {
                dimPath.addRect(hole)
            }
            let outset = Self.windowBorderWidth / 2
            let border = local.insetBy(dx: -outset, dy: -outset)
            if border.intersects(bounds) {
                borderLayer.path = CGPath(rect: border, transform: nil)
            }
        }
        dimLayer.path = dimPath
    }

    // MARK: - Magnifier and size readout

    /// Shows the magnifier if the cursor is over this display, otherwise hides
    /// it. For when the cursor's position is known but no event carries it:
    /// the Overlay appearing, or a drag ending.
    func updateMagnifierFromMouseLocation() {
        guard isAreaMode, dragStart == nil, let window else { return }
        let local = convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        if isCursorOverDisplay(local) {
            showMagnifier(at: local)
        } else {
            hideMagnifier()
        }
    }

    /// Whether a cursor at `local` is on this display. Like the pixel rows,
    /// x is half-open at the right edge and y at the bottom edge: the cursor's
    /// y reaches the display's height on the top row but never 0, so a point
    /// on the edge between two displays belongs to exactly one of them.
    private func isCursorOverDisplay(_ local: CGPoint) -> Bool {
        local.x >= bounds.minX && local.x < bounds.maxX && local.y > bounds.minY && local.y <= bounds.maxY
    }

    /// Positions and shows the magnifier for a cursor at `cursorLocal`, plus
    /// the readout while a Selection exists.
    private func showMagnifier(at cursorLocal: CGPoint) {
        guard isAreaMode, !isMagnifierSuppressed else { return }
        let cursor = SelectionGeometry.clamp(cursorLocal, to: bounds)
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        magnifierLayer.update(cursorLocal: cursor, frozen: frozen)
        if let selection {
            let pixels = SelectionGeometry.pixelRect(
                forLocal: selection,
                displayHeight: frozen.frame.height,
                scale: frozen.captured.scale
            )
            readoutLayer.update(text: SelectionGeometry.sizeText(pixels))
        }
        let showsReadout = selection != nil

        // The magnifier and readout move as one group: the magnifier on top,
        // the readout below it, both left-aligned.
        let magnifierSize = magnifierLayer.bounds.size
        let readoutSize = readoutLayer.bounds.size
        let groupWidth = showsReadout ? max(magnifierSize.width, readoutSize.width) : magnifierSize.width
        let groupHeight = magnifierSize.height + (showsReadout ? Self.readoutGap + readoutSize.height : 0)

        // Right of and below the cursor, flipped to the left and/or above
        // wherever the whole group would leave the display.
        var left = cursor.x + Self.magnifierOffset
        if left + groupWidth > bounds.maxX {
            left = cursor.x - Self.magnifierOffset - groupWidth
        }
        var top = cursor.y - Self.magnifierOffset
        if top - groupHeight < bounds.minY {
            top = cursor.y + Self.magnifierOffset + groupHeight
        }
        left = alignedToPixel(left)
        top = alignedToPixel(top)

        magnifierLayer.position = CGPoint(x: left, y: top - magnifierSize.height)
        readoutLayer.position = CGPoint(x: left, y: top - magnifierSize.height - Self.readoutGap - readoutSize.height)
        magnifierLayer.isHidden = false
        readoutLayer.isHidden = !showsReadout

        CATransaction.commit()
    }

    private func hideMagnifier() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        magnifierLayer.isHidden = true
        readoutLayer.isHidden = true
        CATransaction.commit()
    }

    /// Rounds to this display's pixel grid, so the magnified squares stay sharp.
    private func alignedToPixel(_ value: CGFloat) -> CGFloat {
        let scale = frozen.captured.scale
        return (value * scale).rounded() / scale
    }

    // MARK: - Cursor

    override func cursorUpdate(with event: NSEvent) {
        cursor.set()
    }

    override func mouseMoved(with event: NSEvent) {
        cursor.set()
        if !isAreaMode {
            delegate?.overlayViewDidMoveCursor(self)
        }
        // A drag sends `mouseDragged` instead, but guard anyway: during a
        // drag only its own handler places the magnifier.
        guard isAreaMode, dragStart == nil else { return }
        let local = localPoint(of: event)
        if isCursorOverDisplay(local) {
            showMagnifier(at: local)
        } else {
            hideMagnifier()
        }
    }

    override func mouseEntered(with event: NSEvent) {
        guard isAreaMode, dragStart == nil else { return }
        showMagnifier(at: localPoint(of: event))
    }

    override func mouseExited(with event: NSEvent) {
        // During this view's own drag the magnifier stays, at the clamped cursor.
        guard isAreaMode, dragStart == nil else { return }
        hideMagnifier()
    }

    // MARK: - Mouse

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard isAreaMode else {
            isClickPending = true
            return
        }
        dragStart = SelectionGeometry.clamp(localPoint(of: event), to: bounds)
        selection = nil
        updatePaths()
        delegate?.overlayViewDidBeginDrag(self)
        showMagnifier(at: localPoint(of: event))
    }

    override func mouseDragged(with event: NSEvent) {
        if !isAreaMode {
            // No `mouseMoved` arrives while the button is down, but the
            // highlight must still follow the cursor to where it will be released.
            delegate?.overlayViewDidMoveCursor(self)
        }
        guard isAreaMode, let dragStart else { return }
        // AppKit keeps sending drags to this view even when the cursor is
        // over another display; `rect` clamps the Selection to this one.
        selection = SelectionGeometry.rect(from: dragStart, to: localPoint(of: event), within: bounds)
        updatePaths()
        // Tracking areas send no `mouseMoved` during a drag.
        showMagnifier(at: localPoint(of: event))
    }

    override func mouseUp(with event: NSEvent) {
        if !isAreaMode, isClickPending {
            isClickPending = false
            delegate?.overlayViewDidClick(self)
        }
        guard isAreaMode, let dragStart else { return }
        let rect = SelectionGeometry.rect(from: dragStart, to: localPoint(of: event), within: bounds)
        self.dragStart = nil
        if SelectionGeometry.isLargeEnough(rect) {
            delegate?.overlayView(self, didSelect: rect)
        } else {
            selection = nil
            updatePaths()
            // The Overlay stays open. The drag may have ended on another
            // display, so each view re-checks where the cursor is.
            delegate?.overlayViewDidEndDrag(self)
            updateMagnifierFromMouseLocation()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        delegate?.overlayViewDidCancel(self)
    }

    private func localPoint(of event: NSEvent) -> CGPoint {
        convert(event.locationInWindow, from: nil)
    }

    // MARK: - Keys

    override var acceptsFirstResponder: Bool { true }

    /// Handles `Esc` and the Overlay keymap, and swallows every other key,
    /// so nothing beeps.
    override func keyDown(with event: NSEvent) {
        if event.keyCode == KeyCode.escape {
            delegate?.overlayViewDidCancel(self)
            return
        }
        guard let action = KeymapStore.overlay.action(for: KeyCombo(event: event)) else { return }
        switch action {
        case .wholeDisplay:
            if isAreaMode { delegate?.overlayViewDidRequestWholeDisplay(self) }
        case .screenshotMode, .recordingMode, .toggleMic:
            delegate?.overlayView(self, perform: action)
        }
    }
}
