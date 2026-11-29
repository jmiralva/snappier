import AppKit
import SnappierCore

/// What's on screen around a Recording: a thin red border just outside the
/// recorded area, and before it starts a 3-2-1 countdown in its middle.
/// Both are Snappier windows, which the Recording leaves out.
@MainActor
final class RecordingIndicator {
    private static let borderWidth: CGFloat = 2

    /// The recorded area in AppKit global points.
    private let area: CGRect
    private var borderPanel: NSPanel?
    private var countdownPanel: CountdownPanel?

    init(area: CGRect) {
        self.area = area
    }

    func showBorder() {
        let outset = Self.borderWidth
        let frame = area.insetBy(dx: -outset, dy: -outset)
        let panel = makePanel(frame: frame)
        panel.ignoresMouseEvents = true
        let view = BorderView(frame: CGRect(origin: .zero, size: frame.size))
        view.lineWidth = Self.borderWidth
        panel.contentView = view
        panel.orderFrontRegardless()
        borderPanel = panel
    }

    /// Counts down from `seconds`. Returns false if the user cancelled with
    /// `Esc` or `cancelCountdown()`.
    func countdown(seconds: Int) async -> Bool {
        let size = CGSize(width: 120, height: 120)
        let frame = CGRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height)
        let panel = CountdownPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        configure(panel)
        let view = CountdownView(frame: CGRect(origin: .zero, size: size))
        panel.contentView = view
        panel.orderFrontRegardless()
        panel.makeKey()
        countdownPanel = panel
        defer {
            panel.orderOut(nil)
            countdownPanel = nil
        }
        for n in stride(from: seconds, through: 1, by: -1) {
            view.number = n
            for _ in 0..<10 {
                try? await Task.sleep(for: .milliseconds(100))
                if panel.cancelled { return false }
            }
        }
        return !panel.cancelled
    }

    func cancelCountdown() {
        countdownPanel?.cancelled = true
    }

    var isCountingDown: Bool { countdownPanel != nil }

    func hide() {
        borderPanel?.orderOut(nil)
        borderPanel = nil
        countdownPanel?.orderOut(nil)
        countdownPanel = nil
    }

    private func makePanel(frame: CGRect) -> NSPanel {
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        configure(panel)
        return panel
    }

    private func configure(_ panel: NSPanel) {
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.animationBehavior = .none
    }
}

private final class BorderView: NSView {
    var lineWidth: CGFloat = 2

    override func draw(_ dirtyRect: NSRect) {
        NSColor.systemRed.setStroke()
        let path = NSBezierPath(rect: bounds.insetBy(dx: lineWidth / 2, dy: lineWidth / 2))
        path.lineWidth = lineWidth
        path.stroke()
    }
}

/// Takes `Esc` without activating Snappier.
private final class CountdownPanel: NSPanel {
    var cancelled = false

    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        cancelled = true
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { cancelled = true } else { super.keyDown(with: event) }
    }
}

private final class CountdownView: NSView {
    var number = 3 { didSet { needsDisplay = true } }

    override var acceptsFirstResponder: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.7).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 24, yRadius: 24).fill()
        let text = "\(number)" as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 64, weight: .semibold),
            .foregroundColor: NSColor.white,
        ]
        let size = text.size(withAttributes: attributes)
        text.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2), withAttributes: attributes)
    }
}
