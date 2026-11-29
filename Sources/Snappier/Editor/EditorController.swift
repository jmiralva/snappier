import AppKit
import SnappierCore

/// What the Editor hands back when it closes.
enum EditorOutcome {
    /// `⌘C` or `Return`: the Rendered image and the Annotations it was made
    /// from. `⌘T` also finishes, with the text found in the Rendered image,
    /// which goes to the clipboard instead of the image.
    case finished(rendered: CapturedImage, annotations: [Annotation], crop: CGRect?, text: String? = nil)
    /// `Esc`: nothing to save.
    case closed
}

/// A borderless Editor window that takes keys and typing without making
/// Snappier the active app. macOS may refuse to activate a menu bar app that
/// the user didn't click, so the Editor doesn't depend on activation; and the
/// app the user was in stays active, ready for `⌘V`.
final class EditorWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Opens one Screenshot in the Editor and reports how it was finished.
@MainActor
final class EditorController: NSObject, EditorCanvasDelegate, NSWindowDelegate {
    private static let minimumSize = NSSize(width: 760, height: 160)
    private static let toolbarMargin: CGFloat = 12

    private let captured: CapturedImage
    private let window: EditorWindow
    private let canvas: EditorCanvasView
    private let toolbar: EditorToolbar
    private var toolbarAtTop = false
    private var continuation: CheckedContinuation<EditorOutcome, Never>?
    private var isReadingText = false
    /// What the Editor opened with, to tell whether closing loses anything.
    private let openedAnnotations: [Annotation]
    private let openedCrop: CGRect?
    /// Shows a short message, such as "No text found".
    var showMessage: (@MainActor (String) -> Void)?

    init(captured: CapturedImage, annotations: [Annotation] = [], crop: CGRect? = nil) {
        self.captured = captured
        openedAnnotations = annotations
        openedCrop = crop
        canvas = EditorCanvasView(original: captured.image, scale: captured.scale, annotations: annotations, crop: crop)
        toolbar = EditorToolbar(canvas: canvas)
        window = EditorWindow(
            contentRect: NSRect(origin: .zero, size: Self.minimumSize),
            styleMask: [.borderless, .resizable, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        super.init()
        canvas.delegate = self

        window.isReleasedWhenClosed = false
        window.becomesKeyOnlyIfNeeded = false
        window.hidesOnDeactivate = false
        window.isFloatingPanel = true
        window.hasShadow = true
        window.level = .floating
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.isMovableByWindowBackground = false
        window.backgroundColor = .windowBackgroundColor
        window.delegate = self
        window.title = "Snappier Editor"

        let content = NSView()
        content.wantsLayer = true
        content.layer?.cornerRadius = 10
        content.layer?.masksToBounds = true
        content.layer?.borderWidth = 1
        content.layer?.borderColor = NSColor.separatorColor.cgColor
        canvas.frame = content.bounds
        canvas.autoresizingMask = [.width, .height]
        content.addSubview(canvas)
        content.addSubview(toolbar)
        window.contentView = content
        window.backgroundColor = .clear
        window.isOpaque = false
    }

    /// Shows the Editor and waits until it is finished or closed.
    func run() async -> EditorOutcome {
        placeWindow()
        window.orderFrontRegardless()
        window.makeKey()
        window.makeFirstResponder(canvas)
        Log.editor.info("Editor opened for \(self.captured.image.width, privacy: .public)x\(self.captured.image.height, privacy: .public) px")
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
        }
    }

    /// Sized to the Screenshot at its point size, shrunk to fit the screen
    /// under the cursor, and centered there.
    private func placeWindow() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
        let visible = screen.visibleFrame.insetBy(dx: 40, dy: 40)
        let pointSize = NSSize(
            width: CGFloat(captured.image.width) / captured.scale,
            height: CGFloat(captured.image.height) / captured.scale
        )
        let fit = min(1, visible.width / pointSize.width, visible.height / pointSize.height)
        let size = NSSize(
            width: max((pointSize.width * fit).rounded(), Self.minimumSize.width),
            height: max((pointSize.height * fit).rounded(), Self.minimumSize.height)
        )
        let origin = NSPoint(x: (visible.midX - size.width / 2).rounded(), y: (visible.midY - size.height / 2).rounded())
        window.setFrame(NSRect(origin: origin, size: size), display: false)
        layoutToolbar(animated: false)
    }

    private func layoutToolbar(animated: Bool) {
        guard let content = window.contentView else { return }
        let size = toolbar.fittingSize
        let y = toolbarAtTop ? content.bounds.maxY - size.height - Self.toolbarMargin : Self.toolbarMargin
        let frame = NSRect(x: (content.bounds.midX - size.width / 2).rounded(), y: y, width: size.width, height: size.height)
        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.15
                toolbar.animator().frame = frame
            }
        } else {
            toolbar.frame = frame
        }
    }

    func windowDidResize(_ notification: Notification) {
        layoutToolbar(animated: false)
    }

    // MARK: EditorCanvasDelegate

    func canvasStateDidChange(_ canvas: EditorCanvasView) {
        toolbar.refresh()
    }

    /// Moves the toolbar to the other edge when a drag comes near it.
    func canvas(_ canvas: EditorCanvasView, isDrawingAt point: NSPoint) {
        guard let content = window.contentView else { return }
        let pointInContent = content.convert(point, from: canvas)
        let danger = toolbar.frame.insetBy(dx: -24, dy: -24)
        if danger.contains(pointInContent) {
            toolbarAtTop.toggle()
            layoutToolbar(animated: true)
        }
    }

    func canvasDidFinishDrawing(_ canvas: EditorCanvasView) {}

    func canvasRequestsCopyAndClose(_ canvas: EditorCanvasView) {
        guard !isReadingText else { return }
        let rendered = render()
        close(with: .finished(rendered: rendered, annotations: canvas.annotations, crop: canvas.crop))
    }

    /// `⌘T`: reads the text in the Rendered image, so Blurred text stays
    /// hidden. With no text, the Editor stays open.
    func canvasRequestsCopyText(_ canvas: EditorCanvasView) {
        guard !isReadingText else { return }
        isReadingText = true
        let rendered = render()
        let annotations = canvas.annotations
        let crop = canvas.crop
        Task {
            let text: String
            do {
                text = try await TextRecognition.text(in: rendered.image, scale: rendered.scale)
            } catch {
                Log.editor.error("Text recognition failed: \(error.localizedDescription, privacy: .public)")
                text = ""
            }
            isReadingText = false
            guard !text.isEmpty else {
                Log.editor.info("Copy Text: no text found")
                NSSound.beep()
                showMessage?("No text found")
                return
            }
            close(with: .finished(rendered: rendered, annotations: annotations, crop: crop, text: text))
        }
    }

    private func render() -> CapturedImage {
        let annotations = canvas.annotations
        let crop = canvas.crop
        if annotations.isEmpty && crop == nil { return captured }
        if let image = AnnotationRenderer.render(original: captured.image, annotations: annotations, scale: captured.scale, crop: crop) {
            return CapturedImage(image: image, scale: captured.scale, capturedAt: captured.capturedAt)
        }
        Log.editor.error("Rendering failed; using the Original instead")
        return captured
    }

    /// `Esc` or the Close button. The Screenshot itself is already in the
    /// Library; only Annotations or a Crop made here would be lost, so ask
    /// first when there are any.
    func canvasRequestsClose(_ canvas: EditorCanvasView) {
        if canvas.annotations != openedAnnotations || canvas.crop != openedCrop {
            let alert = NSAlert()
            alert.messageText = "Discard your changes?"
            alert.informativeText = "The Screenshot stays in History, but the markup you added here won't be kept."
            alert.addButton(withTitle: "Discard")
            alert.addButton(withTitle: "Keep Editing")
            alert.buttons[0].hasDestructiveAction = true
            guard alert.runModalInFront() == .alertFirstButtonReturn else {
                window.makeKey()
                window.makeFirstResponder(canvas)
                return
            }
        }
        close(with: .closed)
    }

    private func close(with outcome: EditorOutcome) {
        guard let continuation else { return }
        self.continuation = nil
        window.orderOut(nil)
        window.close()
        Log.editor.info("Editor closed")
        continuation.resume(returning: outcome)
    }
}
