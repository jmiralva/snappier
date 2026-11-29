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
}

/// Shows one display's frozen image, dimmed except for the Selection, and
/// turns mouse and key events into Selections. Its coordinates are
/// display-local points with a bottom-left origin, because its window
/// exactly covers the display.
final class OverlayView: NSView {
    private static let dimColor = NSColor.black.withAlphaComponent(0.4).cgColor
    private static let selectionBorderWidth: CGFloat = 1

    private enum KeyCode {
        static let escape: UInt16 = 53
        static let space: UInt16 = 49
    }

    let frozen: FrozenDisplay
    weak var delegate: OverlayViewDelegate?

    private let mode: OverlayMode
    private let imageLayer = CALayer()
    private let dimLayer = CAShapeLayer()
    private let borderLayer = CAShapeLayer()

    /// Where the current drag began, clamped to the view. `nil` outside a drag.
    private var dragStart: CGPoint?
    /// The Selection being dragged. `nil` when there is none.
    private var selection: CGRect?

    init(frozen: FrozenDisplay, mode: OverlayMode) {
        self.frozen = frozen
        self.mode = mode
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
        borderLayer.lineWidth = Self.selectionBorderWidth
        borderLayer.contentsScale = scale

        for sublayer in [imageLayer, dimLayer, borderLayer] {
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

    /// Redraws the dim (with a hole for the Selection) and the Selection's border.
    private func updatePaths() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        updatePathsWithoutAnimation()
        CATransaction.commit()
    }

    private func updatePathsWithoutAnimation() {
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
    }

    // MARK: - Cursor

    override func cursorUpdate(with event: NSEvent) {
        cursor.set()
    }

    override func mouseMoved(with event: NSEvent) {
        cursor.set()
    }

    // MARK: - Mouse

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard isAreaMode else { return }
        dragStart = SelectionGeometry.clamp(localPoint(of: event), to: bounds)
        selection = nil
        updatePaths()
    }

    override func mouseDragged(with event: NSEvent) {
        guard isAreaMode, let dragStart else { return }
        // AppKit keeps sending drags to this view even when the cursor is
        // over another display; `rect` clamps the Selection to this one.
        selection = SelectionGeometry.rect(from: dragStart, to: localPoint(of: event), within: bounds)
        updatePaths()
    }

    override func mouseUp(with event: NSEvent) {
        guard isAreaMode, let dragStart else { return }
        let rect = SelectionGeometry.rect(from: dragStart, to: localPoint(of: event), within: bounds)
        self.dragStart = nil
        if SelectionGeometry.isLargeEnough(rect) {
            delegate?.overlayView(self, didSelect: rect)
        } else {
            selection = nil
            updatePaths()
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

    /// Handles `Esc` and `Space` and swallows every other key, so nothing beeps.
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case KeyCode.escape:
            delegate?.overlayViewDidCancel(self)
        case KeyCode.space where isAreaMode:
            delegate?.overlayViewDidRequestWholeDisplay(self)
        default:
            break
        }
    }
}
