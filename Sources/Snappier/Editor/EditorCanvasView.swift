import AppKit
import SnappierCore

@MainActor
protocol EditorCanvasDelegate: AnyObject {
    /// The tool, color, width, or undo state changed.
    func canvasStateDidChange(_ canvas: EditorCanvasView)
    /// A drag is at `point` (view coordinates), so the toolbar can move away.
    func canvas(_ canvas: EditorCanvasView, isDrawingAt point: NSPoint)
    func canvasDidFinishDrawing(_ canvas: EditorCanvasView)
    func canvasRequestsCopyAndClose(_ canvas: EditorCanvasView)
    func canvasRequestsClose(_ canvas: EditorCanvasView)
}

/// Shows the Original with its Annotations and handles every tool.
/// Annotation geometry is in image pixels (top-left origin); the view maps
/// between pixels and its own flipped coordinates through `imageRect`.
final class EditorCanvasView: NSView, NSTextViewDelegate {
    weak var delegate: EditorCanvasDelegate?

    let original: CGImage
    let scale: CGFloat
    private(set) var document: EditorDocument

    var tool: EditorTool = .rectangle {
        didSet {
            guard tool != oldValue else { return }
            endTextEditing()
            if tool != .select { selectedID = nil }
            window?.invalidateCursorRects(for: self)
            delegate?.canvasStateDidChange(self)
        }
    }

    var color: AnnotationColor = EditorPreferences.color {
        didSet {
            EditorPreferences.color = color
            restyleSelectionOrText()
            delegate?.canvasStateDidChange(self)
        }
    }

    var width: StrokeWidth = EditorPreferences.width {
        didSet {
            EditorPreferences.width = width
            restyleSelectionOrText()
            delegate?.canvasStateDidChange(self)
        }
    }

    private var selectedID: UUID? {
        didSet { needsDisplay = true }
    }

    /// The Annotation being drawn, before it's added to the document.
    private var draft: Annotation?
    private var drag: Drag?

    private enum Drag {
        case drawing(start: CGPoint)
        case moving(original: Annotation, start: CGPoint)
        case resizing(original: Annotation, handle: AnnotationGeometry.Handle)
    }

    // Text editing
    private var textView: EditorTextView?
    private var editingText: Annotation?
    /// The text Annotation as it was before editing began, nil for a new one.
    private var editingTextOriginal: Annotation?

    init(original: CGImage, scale: CGFloat, annotations: [Annotation]) {
        self.original = original
        self.scale = scale
        self.document = EditorDocument(annotations: annotations)
        super.init(frame: .zero)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    var annotations: [Annotation] { document.annotations }
    var canUndo: Bool { document.canUndo }
    var canRedo: Bool { document.canRedo }
    var isEditingText: Bool { textView != nil }

    // MARK: Coordinates

    /// Where the image sits in the view: centered, scaled to fit.
    var imageRect: NSRect {
        let imageSize = NSSize(width: CGFloat(original.width) / scale, height: CGFloat(original.height) / scale)
        let fit = min(1, bounds.width / imageSize.width, bounds.height / imageSize.height)
        let size = NSSize(width: (imageSize.width * fit).rounded(), height: (imageSize.height * fit).rounded())
        return NSRect(
            x: ((bounds.width - size.width) / 2).rounded(),
            y: ((bounds.height - size.height) / 2).rounded(),
            width: size.width,
            height: size.height
        )
    }

    /// View points per image pixel.
    private var zoom: CGFloat { imageRect.width / CGFloat(original.width) }

    private func pixel(from viewPoint: NSPoint) -> CGPoint {
        let r = imageRect
        return CGPoint(x: (viewPoint.x - r.minX) / zoom, y: (viewPoint.y - r.minY) / zoom)
    }

    private func viewPoint(from pixel: CGPoint) -> NSPoint {
        let r = imageRect
        return NSPoint(x: r.minX + pixel.x * zoom, y: r.minY + pixel.y * zoom)
    }

    /// Click slop, in pixels: about 4 points on screen.
    private var tolerance: CGFloat { 4 / zoom }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()

        let r = imageRect
        ctx.saveGState()
        ctx.clip(to: r)
        ctx.translateBy(x: r.minX, y: r.minY)
        ctx.scaleBy(x: zoom, y: zoom)
        // CGContext.draw expects a bottom-left origin; flip just for the image.
        ctx.saveGState()
        ctx.translateBy(x: 0, y: CGFloat(original.height))
        ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = zoom < 1 ? .high : .none
        ctx.draw(original, in: CGRect(x: 0, y: 0, width: original.width, height: original.height))
        ctx.restoreGState()

        for annotation in document.annotations where annotation.id != editingText?.id {
            AnnotationRenderer.draw(annotation, in: ctx, scale: scale)
        }
        if let draft { AnnotationRenderer.draw(draft, in: ctx, scale: scale) }
        if let editingText { AnnotationRenderer.draw(editingText, in: ctx, scale: scale) }
        ctx.restoreGState()

        drawSelection()
    }

    private func drawSelection() {
        guard tool == .select, let id = selectedID, let annotation = document.annotation(withID: id) else { return }
        let pixelBounds = AnnotationGeometry.bounds(of: annotation, scale: scale)
        let topLeft = viewPoint(from: pixelBounds.origin)
        let box = NSRect(origin: topLeft, size: NSSize(width: pixelBounds.width * zoom, height: pixelBounds.height * zoom))
            .insetBy(dx: -3, dy: -3)
        let path = NSBezierPath(rect: box)
        path.lineWidth = 1
        path.setLineDash([4, 3], count: 2, phase: 0)
        Theme.accent.setStroke()
        path.stroke()

        for (_, point) in AnnotationGeometry.handles(of: annotation) {
            let center = viewPoint(from: point)
            let handle = NSBezierPath(ovalIn: NSRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10))
            NSColor.white.setFill()
            handle.fill()
            Theme.accent.setStroke()
            handle.lineWidth = 1.5
            handle.stroke()
        }
    }

    override func resetCursorRects() {
        switch tool {
        case .select: addCursorRect(bounds, cursor: .arrow)
        case .text: addCursorRect(bounds, cursor: .iBeam)
        default: addCursorRect(bounds, cursor: .crosshair)
        }
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let viewPoint = convert(event.locationInWindow, from: nil)
        let point = pixel(from: viewPoint)

        if isEditingText {
            // A click outside the text ends editing; a click inside keeps it.
            if let editingText, AnnotationGeometry.hitTest(editingText, at: point, tolerance: tolerance, scale: scale) {
                window?.makeFirstResponder(textView)
                return
            }
            endTextEditing()
            if tool == .text { return }
        }

        switch tool {
        case .select:
            if let id = selectedID, let selected = document.annotation(withID: id),
               let handle = AnnotationGeometry.handle(of: selected, at: point, tolerance: 7 / zoom) {
                drag = .resizing(original: selected, handle: handle)
                return
            }
            if let hit = AnnotationGeometry.topmost(in: document.annotations, at: point, tolerance: tolerance, scale: scale) {
                selectedID = hit.id
                if event.clickCount == 2, case .text = hit.shape {
                    beginTextEditing(hit)
                    return
                }
                drag = .moving(original: hit, start: point)
            } else {
                selectedID = nil
            }
        case .text:
            if let hit = document.annotations.last(where: {
                if case .text = $0.shape { return AnnotationGeometry.hitTest($0, at: point, tolerance: tolerance, scale: scale) }
                return false
            }) {
                beginTextEditing(hit)
            } else {
                let size = width.textPoints * scale
                // Put the click at the middle of the first line, like a caret.
                let origin = CGPoint(x: point.x, y: point.y - size * 0.6)
                beginTextEditing(Annotation(shape: .text(origin: origin, string: ""), color: color, width: width), isNew: true)
            }
        case .rectangle, .arrow, .pen:
            drag = .drawing(start: point)
            draft = makeShape(from: point, to: point, previous: nil)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let viewPoint = convert(event.locationInWindow, from: nil)
        let point = pixel(from: viewPoint)
        switch drag {
        case .drawing(let start):
            draft = makeShape(from: start, to: point, previous: draft)
            delegate?.canvas(self, isDrawingAt: viewPoint)
        case .moving(let original, let start):
            let moved = original.offset(by: CGVector(dx: point.x - start.x, dy: point.y - start.y))
            replaceLive(moved)
            delegate?.canvas(self, isDrawingAt: viewPoint)
        case .resizing(let original, let handle):
            replaceLive(AnnotationGeometry.moving(handle, of: original, to: point))
            delegate?.canvas(self, isDrawingAt: viewPoint)
        case nil:
            return
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            drag = nil
            draft = nil
            needsDisplay = true
            delegate?.canvasDidFinishDrawing(self)
            delegate?.canvasStateDidChange(self)
        }
        switch drag {
        case .drawing:
            if let draft, !draft.isDegenerate { document.add(draft) }
        case .moving(let original, _), .resizing(let original, _):
            // The live edits bypassed undo; record the whole move as one step.
            guard let current = document.annotation(withID: original.id), current != original else { return }
            liveRestore(original)
            document.update(current)
        case nil:
            break
        }
    }

    private func makeShape(from start: CGPoint, to end: CGPoint, previous: Annotation?) -> Annotation {
        let id = previous?.id ?? UUID()
        let shape: Annotation.Shape
        switch tool {
        case .arrow:
            shape = .arrow(from: start, to: end)
        case .pen:
            if case .pen(let points)? = previous?.shape {
                shape = .pen(points + [end])
            } else {
                shape = .pen([start])
            }
        default:
            shape = .rectangle(CGRect(corner: start, corner: end))
        }
        return Annotation(id: id, shape: shape, color: color, width: width)
    }

    // Live edits during a drag don't go on the undo stack until mouse-up.
    private func replaceLive(_ annotation: Annotation) {
        var list = document.annotations
        guard let index = list.firstIndex(where: { $0.id == annotation.id }) else { return }
        list[index] = annotation
        document.replaceWithoutHistory(list)
    }

    private func liveRestore(_ annotation: Annotation) {
        replaceLive(annotation)
    }

    // MARK: Keys

    override func keyDown(with event: NSEvent) {
        if !handle(KeyCombo(event: event)) {
            super.keyDown(with: event)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let combo = KeyCombo(event: event)
        guard combo.modifiers.contains(.command) else { return super.performKeyEquivalent(with: event) }
        if isEditingText {
            // While typing, only finishing is ours; undo and the rest belong to the text.
            guard let action = KeymapStore.editor.action(for: combo), action == .copyAndClose else {
                return super.performKeyEquivalent(with: event)
            }
        }
        return handle(combo) || super.performKeyEquivalent(with: event)
    }

    /// Runs the action bound to `combo`. Returns false if it has none.
    @discardableResult
    func handle(_ combo: KeyCombo) -> Bool {
        if combo.key == KeyCombo.Named.escape && combo.modifiers.isEmpty {
            // Esc is fixed: stop typing, then deselect, then close.
            if isEditingText {
                endTextEditing()
            } else if selectedID != nil {
                selectedID = nil
            } else {
                delegate?.canvasRequestsClose(self)
            }
            return true
        }
        guard let action = KeymapStore.editor.action(for: combo) else { return false }
        perform(action)
        return true
    }

    func perform(_ action: EditorAction) {
        if let tool = EditorTool(action: action) {
            self.tool = tool
            return
        }
        if let color = action.color {
            self.color = color
            return
        }
        switch action {
        case .thinner: width = width.thinner
        case .thicker: width = width.thicker
        case .copyAndClose, .copyAndCloseAlternate:
            endTextEditing()
            delegate?.canvasRequestsCopyAndClose(self)
        case .undo: undo()
        case .redo, .redoAlternate: redo()
        case .deleteSelection, .deleteSelectionForward:
            if let id = selectedID {
                document.remove(id: id)
                selectedID = nil
                delegate?.canvasStateDidChange(self)
            }
        default: break
        }
    }

    func undo() {
        endTextEditing()
        document.undo()
        dropStaleSelection()
    }

    func redo() {
        endTextEditing()
        document.redo()
        dropStaleSelection()
    }

    private func dropStaleSelection() {
        if let id = selectedID, document.annotation(withID: id) == nil { selectedID = nil }
        needsDisplay = true
        delegate?.canvasStateDidChange(self)
    }

    /// A new color or width also applies to the selected Annotation or the text being typed.
    private func restyleSelectionOrText() {
        if var text = editingText {
            text.color = color
            text.width = width
            editingText = text
            updateTextViewStyle()
        } else if tool == .select, let id = selectedID, var selected = document.annotation(withID: id) {
            selected.color = color
            selected.width = width
            document.update(selected)
        }
        needsDisplay = true
    }

    // MARK: Text

    private func beginTextEditing(_ annotation: Annotation, isNew: Bool = false) {
        guard case .text(_, let string) = annotation.shape else { return }
        endTextEditing()
        editingText = annotation
        editingTextOriginal = isNew ? nil : annotation
        selectedID = nil

        let textView = EditorTextView()
        textView.delegate = self
        textView.drawsBackground = false
        textView.isRichText = false
        textView.allowsUndo = true
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isHorizontallyResizable = true
        textView.isVerticallyResizable = true
        textView.string = string
        self.textView = textView
        updateTextViewStyle()
        addSubview(textView)
        window?.makeFirstResponder(textView)
        textView.setSelectedRange(NSRange(location: (string as NSString).length, length: 0))
        needsDisplay = true
    }

    /// The canvas draws the text itself, so it looks exactly like the result;
    /// the text view only supplies the caret and selection.
    private func updateTextViewStyle() {
        guard let textView, let editingText, case .text(let origin, let string) = editingText.shape else { return }
        let pointSize = editingText.width.textPoints * scale * zoom
        let font = AnnotationRenderer.font(size: pointSize) as NSFont
        let paragraph = NSMutableParagraphStyle()
        let lineHeight = (font.ascender - font.descender + font.leading).rounded(.up)
        paragraph.minimumLineHeight = lineHeight
        paragraph.maximumLineHeight = lineHeight
        textView.font = font
        textView.textColor = .clear
        textView.insertionPointColor = editingText.color == .black ? .white : .black
        textView.defaultParagraphStyle = paragraph
        textView.typingAttributes = [.font: font, .foregroundColor: NSColor.clear, .paragraphStyle: paragraph]
        textView.textStorage?.setAttributes(
            [.font: font, .foregroundColor: NSColor.clear, .paragraphStyle: paragraph],
            range: NSRange(location: 0, length: (string as NSString).length)
        )
        textView.selectedTextAttributes = [.backgroundColor: Theme.accent.withAlphaComponent(0.3)]
        let bounds = AnnotationRenderer.textBounds(string.isEmpty ? " " : string, at: origin, size: editingText.width.textPoints * scale)
        let topLeft = viewPoint(from: origin)
        textView.frame = NSRect(
            x: topLeft.x,
            y: topLeft.y,
            width: max(bounds.width * zoom + pointSize, 40),
            height: max(bounds.height * zoom, lineHeight)
        )
    }

    func textDidChange(_ notification: Notification) {
        guard let textView, var text = editingText, case .text(let origin, _) = text.shape else { return }
        text.shape = .text(origin: origin, string: textView.string)
        editingText = text
        updateTextViewStyle()
        needsDisplay = true
    }

    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            endTextEditing()
            return true
        }
        return false
    }

    /// Commits the text being typed, if any, as one undoable step.
    func endTextEditing() {
        guard let textView, let text = editingText else { return }
        self.textView = nil
        editingText = nil
        // Take keys back before the text view goes: removing a first
        // responder leaves the window itself first responder, and keys get lost.
        if let window, window.firstResponder === textView || !(window.firstResponder is NSView) {
            window.makeFirstResponder(self)
        }
        textView.removeFromSuperview()
        if let window, !(window.firstResponder is NSView) {
            window.makeFirstResponder(self)
        }
        if let before = editingTextOriginal {
            if text.isDegenerate {
                document.remove(id: before.id)
            } else {
                document.update(text)
            }
        } else if !text.isDegenerate {
            document.add(text)
        }
        editingTextOriginal = nil
        needsDisplay = true
        delegate?.canvasStateDidChange(self)
    }

    override func layout() {
        super.layout()
        updateTextViewStyle()
    }
}

/// The text view used while typing a text Annotation.
final class EditorTextView: NSTextView {
    override var acceptsFirstResponder: Bool { true }
}
