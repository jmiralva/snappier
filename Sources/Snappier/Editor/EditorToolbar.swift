import AppKit
import SnappierCore

/// The floating toolbar over the image: tools, the six colors, the three
/// widths, then Undo, Redo, Copy, and Close.
final class EditorToolbar: NSVisualEffectView {
    private weak var canvas: EditorCanvasView?
    private var toolButtons: [(EditorTool, NSButton)] = []
    private var colorButtons: [(AnnotationColor, NSButton)] = []
    private var widthButtons: [(StrokeWidth, NSButton)] = []
    private var undoButton: NSButton!
    private var redoButton: NSButton!

    init(canvas: EditorCanvasView) {
        self.canvas = canvas
        super.init(frame: .zero)
        material = .hudWindow
        blendingMode = .withinWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.masksToBounds = true
        appearance = NSAppearance(named: .vibrantDark)

        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 2
        stack.edgeInsets = NSEdgeInsets(top: 6, left: 8, bottom: 6, right: 8)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        for tool in EditorTool.allCases {
            let image = NSImage(systemSymbolName: tool.symbolName, accessibilityDescription: tool.title)?
                .withSymbolConfiguration(.init(pointSize: 14, weight: .medium))
            let button = makeButton(image: image, action: #selector(pickTool(_:)))
            button.toolTip = KeymapStore.tooltip(tool.title, for: tool.action)
            button.setAccessibilityLabel(tool.title)
            toolButtons.append((tool, button))
            stack.addArrangedSubview(button)
        }
        stack.addArrangedSubview(separator())

        let colorActions: [EditorAction] = [.color1, .color2, .color3, .color4, .color5, .color6]
        for action in colorActions {
            guard let color = action.color else { continue }
            let button = makeButton(image: nil, action: #selector(pickColor(_:)))
            button.toolTip = KeymapStore.tooltip(color.displayName, for: action)
            button.setAccessibilityLabel(color.displayName)
            colorButtons.append((color, button))
            stack.addArrangedSubview(button)
        }
        stack.addArrangedSubview(separator())

        let widthNames = ["Thin", "Medium", "Thick"]
        for width in StrokeWidth.allCases {
            let button = makeButton(image: Self.widthImage(width), action: #selector(pickWidth(_:)))
            button.toolTip = "\(widthNames[width.rawValue]) (\(KeymapStore.editor.combo(for: .thinner)?.displayString ?? "") \(KeymapStore.editor.combo(for: .thicker)?.displayString ?? ""))"
            button.setAccessibilityLabel(widthNames[width.rawValue])
            widthButtons.append((width, button))
            stack.addArrangedSubview(button)
        }
        stack.addArrangedSubview(separator())

        undoButton = actionButton("arrow.uturn.backward", KeymapStore.tooltip("Undo", for: .undo), #selector(undo))
        redoButton = actionButton("arrow.uturn.forward", KeymapStore.tooltip("Redo", for: .redo), #selector(redo))
        stack.addArrangedSubview(undoButton)
        stack.addArrangedSubview(redoButton)
        stack.addArrangedSubview(separator())
        stack.addArrangedSubview(actionButton("doc.on.doc", KeymapStore.tooltip("Copy and close", for: .copyAndClose), #selector(copyAndClose)))
        stack.addArrangedSubview(actionButton("xmark", "Close without copying (Esc)", #selector(closeEditor)))
        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    // The toolbar is chrome: clicks on it must not start drawing underneath.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func makeButton(image: NSImage?, action: Selector) -> NSButton {
        let button = NSButton(image: image ?? NSImage(), target: self, action: action)
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.wantsLayer = true
        button.layer?.cornerRadius = 6
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: 28).isActive = true
        button.heightAnchor.constraint(equalToConstant: 28).isActive = true
        button.contentTintColor = .white
        return button
    }

    private func actionButton(_ symbol: String, _ tooltip: String, _ action: Selector) -> NSButton {
        let title = tooltip.components(separatedBy: " (").first ?? tooltip
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .medium))
        let button = makeButton(image: image, action: action)
        button.toolTip = tooltip
        button.setAccessibilityLabel(title)
        return button
    }

    private func separator() -> NSView {
        let line = NSBox()
        line.boxType = .separator
        line.translatesAutoresizingMaskIntoConstraints = false
        line.widthAnchor.constraint(equalToConstant: 9).isActive = true
        return line
    }

    /// Updates the highlighted tool, color, and width.
    func refresh() {
        guard let canvas else { return }
        for (tool, button) in toolButtons {
            let on = tool == canvas.tool
            button.layer?.backgroundColor = on ? Theme.accent.cgColor : nil
        }
        for (color, button) in colorButtons {
            button.image = Self.swatch(color, selected: color == canvas.color)
        }
        for (width, button) in widthButtons {
            button.layer?.backgroundColor = width == canvas.width ? NSColor.white.withAlphaComponent(0.22).cgColor : nil
        }
        undoButton.isEnabled = canvas.canUndo
        redoButton.isEnabled = canvas.canRedo
        undoButton.alphaValue = canvas.canUndo ? 1 : 0.35
        redoButton.alphaValue = canvas.canRedo ? 1 : 0.35
    }

    @objc private func undo() {
        canvas?.perform(.undo)
        window?.makeFirstResponder(canvas)
    }

    @objc private func redo() {
        canvas?.perform(.redo)
        window?.makeFirstResponder(canvas)
    }

    @objc private func copyAndClose() {
        canvas?.perform(.copyAndClose)
    }

    @objc private func closeEditor() {
        canvas?.requestClose()
    }

    @objc private func pickTool(_ sender: NSButton) {
        guard let tool = toolButtons.first(where: { $0.1 === sender })?.0 else { return }
        canvas?.tool = tool
        window?.makeFirstResponder(canvas)
    }

    @objc private func pickColor(_ sender: NSButton) {
        guard let color = colorButtons.first(where: { $0.1 === sender })?.0 else { return }
        canvas?.color = color
        if canvas?.isEditingText == false { window?.makeFirstResponder(canvas) }
    }

    @objc private func pickWidth(_ sender: NSButton) {
        guard let width = widthButtons.first(where: { $0.1 === sender })?.0 else { return }
        canvas?.width = width
        if canvas?.isEditingText == false { window?.makeFirstResponder(canvas) }
    }

    private static func swatch(_ color: AnnotationColor, selected: Bool) -> NSImage {
        NSImage(size: NSSize(width: 22, height: 22), flipped: false) { rect in
            if selected {
                let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
                ring.lineWidth = 2
                Theme.accent.setStroke()
                ring.stroke()
            }
            let dot = NSBezierPath(ovalIn: rect.insetBy(dx: 5, dy: 5))
            color.nsColor.setFill()
            dot.fill()
            if color == .black {
                NSColor.white.withAlphaComponent(0.6).setStroke()
                dot.lineWidth = 1
                dot.stroke()
            }
            return true
        }
    }

    private static func widthImage(_ width: StrokeWidth) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            let path = NSBezierPath()
            path.move(to: NSPoint(x: 2, y: rect.midY))
            path.line(to: NSPoint(x: rect.maxX - 2, y: rect.midY))
            path.lineWidth = [1.5, 3, 6][width.rawValue]
            path.lineCapStyle = .round
            NSColor.black.setStroke()
            path.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }
}
