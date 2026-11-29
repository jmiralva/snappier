import AppKit
import SnappierCore

/// What the grid asks its owner to do.
@MainActor
protocol HistoryGridDelegate: AnyObject {
    func historyGrid(_ grid: HistoryGridView, copy url: URL)
    func historyGrid(_ grid: HistoryGridView, edit url: URL)
    func historyGrid(_ grid: HistoryGridView, trash urls: [URL])
    func historyGrid(_ grid: HistoryGridView, showInFinder url: URL)
    func historyGrid(_ grid: HistoryGridView, copyText url: URL)
    func historyGrid(_ grid: HistoryGridView, setKept kept: Bool, for url: URL)
    func historyGridPaste(_ grid: HistoryGridView)
    func historyGridFind(_ grid: HistoryGridView)
    func historyGridClose(_ grid: HistoryGridView)
}

/// The thumbnail grid: 3 per row under date headers, drawn directly rather
/// than with a view per Capture so a large Library stays cheap. Hover shows
/// copy, edit, and trash buttons; keys act on the hovered Capture.
@MainActor
final class HistoryGridView: NSView, NSDraggingSource {
    weak var delegate: HistoryGridDelegate?
    let thumbnails = ThumbnailCache()

    private(set) var items: [CaptureItem] = []
    private(set) var layout = HistoryLayout(width: 0, groups: [])
    private(set) var hovered: URL?
    private(set) var selection = HistorySelection()
    /// Captures showing a short message ("Copied"), with when it ends.
    private var flashes: [URL: (text: String, end: ContinuousClock.Instant)] = [:]
    /// Shown instead of the grid when nothing matches a search.
    var emptyMessage: (title: String, hint: String) = ("No captures yet", "Screenshots you take show up here.")
    private var mouseDown: (point: NSPoint, url: URL?, button: HoverButton?)?
    private var trackingArea: NSTrackingArea?

    enum HoverButton: CaseIterable {
        case copy, edit, trash

        var symbol: String {
            switch self {
            case .copy: "doc.on.doc"
            case .edit: "pencil"
            case .trash: "trash"
            }
        }

        var action: HistoryAction {
            switch self {
            case .copy: .copy
            case .edit: .edit
            case .trash: .trash
            }
        }

        var title: String {
            switch self {
            case .copy: "Copy"
            case .edit: "Edit"
            case .trash: "Move to Trash"
            }
        }
    }

    private static let buttonSize: CGFloat = 22
    private static let flashDuration: Duration = .milliseconds(900)

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Data

    /// Captures kept from auto-delete, read from the files when items are set.
    private(set) var kept: Set<URL> = []

    /// Updates one Capture's pin badge after Keep is toggled.
    func setKept(_ isKept: Bool, for url: URL) {
        if isKept { kept.insert(url) } else { kept.remove(url) }
        invalidate(url)
    }

    func setItems(_ items: [CaptureItem], now: Date = Date()) {
        self.items = items
        kept = Set(items.lazy.map(\.url).filter(KeptMarker.isKept))
        selection.prune(keeping: items)
        if let hovered, !items.contains(where: { $0.url == hovered }) { self.hovered = nil }
        relayout(now: now)
    }

    func relayout(now: Date = Date()) {
        layout = HistoryLayout(width: bounds.width, groups: HistoryGroup.grouped(items, now: now))
        needsDisplay = true
    }

    /// The height the grid wants, for sizing the panel.
    var contentHeight: CGFloat { items.isEmpty ? 150 : layout.height }

    override func setFrameSize(_ newSize: NSSize) {
        let widthChanged = newSize.width != frame.width
        super.setFrameSize(newSize)
        if widthChanged { relayout() }
    }

    // MARK: Hover

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        setHovered(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseEntered(with event: NSEvent) {
        setHovered(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
        setHovered(nil)
    }

    /// Picks the hovered Capture from where the mouse is now, e.g. after the
    /// panel opens under a still cursor or the grid scrolls.
    func refreshHoverFromMouse() {
        guard let window else { return }
        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        setHovered(at: point)
    }

    private func setHovered(at point: NSPoint) {
        setHovered(visibleRect.contains(point) ? layout.item(at: point)?.url : nil)
    }

    private func setHovered(_ url: URL?) {
        guard url != hovered else { return }
        for old in [hovered, url].compactMap({ $0 }) { invalidate(old) }
        hovered = url
    }

    private func invalidate(_ url: URL) {
        if let cell = layout.cell(for: url) { setNeedsDisplay(cell.rect.insetBy(dx: -3, dy: -3)) }
    }

    private func buttonRects(in thumbnail: CGRect) -> [(HoverButton, CGRect)] {
        let size = Self.buttonSize
        var x = thumbnail.maxX - 4 - size
        var result: [(HoverButton, CGRect)] = []
        for button in HoverButton.allCases.reversed() {
            result.insert((button, CGRect(x: x, y: thumbnail.minY + 4, width: size, height: size)), at: 0)
            x -= size + 3
        }
        return result
    }

    private func hoverButton(at point: NSPoint) -> (URL, HoverButton)? {
        guard let url = hovered, let cell = layout.cell(for: url), cell.thumbnailRect.width >= 80 else { return nil }
        return buttonRects(in: cell.thumbnailRect).first { $0.1.insetBy(dx: -2, dy: -2).contains(point) }.map { (url, $0.0) }
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        setHovered(at: point)
        let button = hoverButton(at: point)
        mouseDown = (point, button?.0 ?? layout.item(at: point)?.url, button?.1)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let down = mouseDown, down.button == nil, let url = down.url else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard hypot(point.x - down.point.x, point.y - down.point.y) > 4 else { return }
        mouseDown = nil
        beginDrag(of: url, event: event)
    }

    override func mouseUp(with event: NSEvent) {
        guard let down = mouseDown else { return }
        mouseDown = nil
        guard let url = down.url else { return }
        let point = convert(event.locationInWindow, from: nil)
        if let button = down.button {
            // A hover button only fires if the mouse is still on it.
            guard hoverButton(at: point)?.1 == button else { return }
            perform(button.action, on: url)
            return
        }
        guard layout.cell(for: url)?.rect.contains(point) == true else { return }
        switch event.clickCount {
        case 1: perform(.copy, on: url)
        case 2: perform(.edit, on: url)
        default: break
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        guard let url = layout.item(at: point)?.url else { return nil }
        setHovered(url)
        return contextMenu(for: url)
    }

    /// Copy, Copy Text, Edit, Show in Finder, Keep, Move to Trash.
    func contextMenu(for url: URL) -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, _ action: HistoryAction?, _ handler: @escaping @MainActor () -> Void) {
            let item = ClosureMenuItem(title: title, handler: handler)
            if let action, let combo = KeymapStore.history.combo(for: action) { item.setKeyCombo(combo) }
            menu.addItem(item)
        }
        add("Copy", .copy) { [weak self] in self?.perform(.copy, on: url) }
        if CaptureKind(fileExtension: url.pathExtension) == .screenshot {
            add("Copy Text", nil) { [weak self] in
                guard let self else { return }
                self.delegate?.historyGrid(self, copyText: url)
            }
        }
        add("Edit", .edit) { [weak self] in self?.perform(.edit, on: url) }
        add("Show in Finder", nil) { [weak self] in
            guard let self else { return }
            self.delegate?.historyGrid(self, showInFinder: url)
        }
        menu.addItem(.separator())
        add("Keep", .keep) { [weak self] in self?.perform(.keep, on: url) }
        menu.items.last?.state = kept.contains(url) ? .on : .off
        menu.items.last?.toolTip = "Kept captures are never auto-deleted."

        if selection.urls.count > 1, selection.contains(url) {
            add("Move \(selection.urls.count) to Trash", .trashSelected) { [weak self] in self?.perform(.trashSelected, on: nil) }
        } else {
            add("Move to Trash", .trash) { [weak self] in self?.perform(.trash, on: url) }
        }
        return menu
    }

    // MARK: Keys

    override func keyDown(with event: NSEvent) {
        let combo = KeyCombo(event: event)
        if combo.key == KeyCombo.Named.escape, combo.modifiers.isEmpty {
            // Esc clears a selection first, then closes.
            if selection.isEmpty {
                delegate?.historyGridClose(self)
            } else {
                selection.clear()
                needsDisplay = true
            }
            return
        }
        guard let action = KeymapStore.history.action(for: combo) else {
            super.keyDown(with: event)
            return
        }
        perform(action, on: hovered)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self, event.type == .keyDown,
              let action = KeymapStore.history.action(for: KeyCombo(event: event)),
              KeymapStore.history.combo(for: action)?.modifiers.isEmpty == false
        else { return super.performKeyEquivalent(with: event) }
        perform(action, on: hovered)
        return true
    }

    /// Runs one History action. Actions that need a Capture use `url` (the
    /// hovered one for keys) and do nothing without one.
    func perform(_ action: HistoryAction, on url: URL?) {
        switch action {
        case .paste:
            delegate?.historyGridPaste(self)
        case .find:
            delegate?.historyGridFind(self)
        case .selectAll:
            selection.selectAll(items)
            needsDisplay = true
        case .trashSelected:
            let urls = selection.ordered(in: items)
            guard !urls.isEmpty else { return NSSound.beep() }
            selection.clear()
            delegate?.historyGrid(self, trash: urls)
        case .copy, .edit, .trash, .toggleSelection, .keep:
            guard let url else { return }
            switch action {
            case .keep:
                delegate?.historyGrid(self, setKept: !kept.contains(url), for: url)
            case .copy:
                delegate?.historyGrid(self, copy: url)
            case .edit:
                delegate?.historyGrid(self, edit: url)
            case .trash:
                delegate?.historyGrid(self, trash: [url])
            default:
                selection.toggle(url)
                invalidate(url)
            }
        }
    }

    /// Shows a short message ("Copied") over a thumbnail for a moment.
    func flash(_ text: String, on url: URL) {
        let end = ContinuousClock.now + Self.flashDuration
        flashes[url] = (text, end)
        invalidate(url)
        Task { [weak self] in
            try? await Task.sleep(for: Self.flashDuration)
            guard let self, self.flashes[url]?.end == end else { return }
            self.flashes[url] = nil
            self.invalidate(url)
        }
    }

    // MARK: Drag out

    private func beginDrag(of url: URL, event: NSEvent) {
        guard let cell = layout.cell(for: url) else { return }
        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        if let thumb = thumbnails.image(for: url) {
            let frame = Self.aspectFit(thumb, in: cell.thumbnailRect)
            item.setDraggingFrame(frame, contents: NSImage(cgImage: thumb, size: frame.size))
        } else {
            item.setDraggingFrame(cell.thumbnailRect, contents: NSImage(systemSymbolName: "photo", accessibilityDescription: nil))
        }
        Log.history.info("Dragging \(url.lastPathComponent, privacy: .public)")
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        // Outside apps get a copy; the Library keeps its file.
        context == .outsideApplication ? .copy : []
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard !items.isEmpty else { return drawEmptyState() }
        let headerAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]
        for section in layout.sections {
            if section.headerRect.intersects(dirtyRect) {
                let title = section.group.rawValue as NSString
                let size = title.size(withAttributes: headerAttributes)
                title.draw(at: NSPoint(x: section.headerRect.minX + 2, y: section.headerRect.maxY - size.height - 5), withAttributes: headerAttributes)
            }
            for cell in section.cells where cell.rect.insetBy(dx: -3, dy: -3).intersects(dirtyRect) {
                draw(cell, group: section.group)
            }
        }
    }

    private func draw(_ cell: HistoryLayout.Cell, group: HistoryGroup) {
        let url = cell.item.url
        let thumbRect = cell.thumbnailRect
        let isHovered = hovered == url
        let isSelected = selection.contains(url)
        let rounded = NSBezierPath(roundedRect: thumbRect, xRadius: 6, yRadius: 6)

        NSColor.labelColor.withAlphaComponent(0.07).setFill()
        rounded.fill()
        if let image = thumbnails.thumbnail(for: url, onLoad: { [weak self] in self?.invalidate(url) }) {
            NSGraphicsContext.saveGraphicsState()
            rounded.addClip()
            let target = Self.aspectFit(image, in: thumbRect.insetBy(dx: 2, dy: 2))
            NSImage(cgImage: image, size: target.size).draw(in: target, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
            NSGraphicsContext.restoreGraphicsState()
        } else if cell.item.kind == .recording {
            drawSymbol("film", in: thumbRect.insetBy(dx: thumbRect.width * 0.35, dy: thumbRect.height * 0.3), color: .tertiaryLabelColor)
        }

        if cell.item.kind == .recording {
            drawRecordingBadge(duration: thumbnails.duration(for: url), in: thumbRect)
        }
        if kept.contains(url) {
            drawKeptBadge(in: thumbRect)
        }

        if let flash = flashes[url] {
            NSColor.black.withAlphaComponent(0.55).setFill()
            rounded.fill()
            let text = flash.text as NSString
            let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.white]
            let size = text.size(withAttributes: attributes)
            text.draw(at: NSPoint(x: thumbRect.midX - size.width / 2, y: thumbRect.midY - size.height / 2), withAttributes: attributes)
        }

        if isSelected {
            Theme.accent.setStroke()
            let ring = NSBezierPath(roundedRect: thumbRect.insetBy(dx: 1, dy: 1), xRadius: 6, yRadius: 6)
            ring.lineWidth = 2.5
            ring.stroke()
            let badge = CGRect(x: thumbRect.minX + 5, y: thumbRect.minY + 5, width: 18, height: 18)
            Theme.accent.setFill()
            NSBezierPath(ovalIn: badge).fill()
            drawSymbol("checkmark", in: badge.insetBy(dx: 4.5, dy: 4.5), color: .white)
        } else if isHovered {
            NSColor.labelColor.withAlphaComponent(0.35).setStroke()
            let ring = NSBezierPath(roundedRect: thumbRect.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
            ring.lineWidth = 1.5
            ring.stroke()
        }

        if isHovered, flashes[url] == nil, thumbRect.width >= 80 {
            for (button, rect) in buttonRects(in: thumbRect) {
                NSColor.black.withAlphaComponent(0.62).setFill()
                NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5).fill()
                drawSymbol(button.symbol, in: rect.insetBy(dx: 5, dy: 5), color: .white)
            }
        }

        let caption = Self.caption(for: cell.item, group: group) as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]
        let size = caption.size(withAttributes: attributes)
        caption.draw(at: NSPoint(x: cell.rect.midX - size.width / 2, y: thumbRect.maxY + 2), withAttributes: attributes)
    }

    /// A small pin in the bottom-left corner: never auto-deleted.
    private func drawKeptBadge(in thumbRect: CGRect) {
        let badge = CGRect(x: thumbRect.minX + 5, y: thumbRect.maxY - 18 - 5, width: 18, height: 18)
        NSColor.black.withAlphaComponent(0.62).setFill()
        NSBezierPath(ovalIn: badge).fill()
        drawSymbol("pin.fill", in: badge.insetBy(dx: 4.5, dy: 4), color: .white)
    }

    /// A small "▶︎ 0:12" in the bottom-right corner.
    private func drawRecordingBadge(duration: Double?, in thumbRect: CGRect) {
        let text = (duration.map { RecordingRules.durationText($0) } ?? "") as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .semibold),
            .foregroundColor: NSColor.white,
        ]
        let textSize = text.size(withAttributes: attributes)
        let iconWidth: CGFloat = 8
        let width = iconWidth + (text.length > 0 ? 4 + textSize.width : 0) + 10
        let badge = CGRect(x: thumbRect.maxX - width - 5, y: thumbRect.maxY - 18 - 5, width: width, height: 18)
        NSColor.black.withAlphaComponent(0.65).setFill()
        NSBezierPath(roundedRect: badge, xRadius: 5, yRadius: 5).fill()
        drawSymbol("play.fill", in: CGRect(x: badge.minX + 5, y: badge.midY - 4, width: iconWidth, height: 8), color: .white)
        if text.length > 0 {
            text.draw(at: NSPoint(x: badge.minX + 5 + iconWidth + 4, y: badge.midY - textSize.height / 2), withAttributes: attributes)
        }
    }

    private func drawEmptyState() {
        let title = emptyMessage.title as NSString
        let titleAttributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.secondaryLabelColor]
        let hint = emptyMessage.hint as NSString
        let hintAttributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.tertiaryLabelColor]
        let titleSize = title.size(withAttributes: titleAttributes)
        let hintSize = hint.size(withAttributes: hintAttributes)
        let top = bounds.midY - (titleSize.height + 4 + hintSize.height) / 2
        title.draw(at: NSPoint(x: bounds.midX - titleSize.width / 2, y: top), withAttributes: titleAttributes)
        hint.draw(at: NSPoint(x: bounds.midX - hintSize.width / 2, y: top + titleSize.height + 4), withAttributes: hintAttributes)
    }

    private func drawSymbol(_ name: String, in rect: CGRect, color: NSColor) {
        let config = NSImage.SymbolConfiguration(pointSize: rect.height, weight: .semibold)
            .applying(.init(paletteColors: [color]))
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else { return }
        let size = symbol.size
        let scale = min(rect.width / size.width, rect.height / size.height)
        let target = CGRect(x: rect.midX - size.width * scale / 2, y: rect.midY - size.height * scale / 2, width: size.width * scale, height: size.height * scale)
        symbol.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    static func aspectFit(_ image: CGImage, in rect: CGRect) -> CGRect {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        guard w > 0, h > 0 else { return rect }
        let scale = min(rect.width / w, rect.height / h)
        let size = CGSize(width: (w * scale).rounded(), height: (h * scale).rounded())
        return CGRect(x: (rect.midX - size.width / 2).rounded(), y: (rect.midY - size.height / 2).rounded(), width: size.width, height: size.height)
    }

    /// "10:05" today and yesterday, "Wed 10:05" this week, "Nov 27" before.
    static func caption(for item: CaptureItem, group: HistoryGroup) -> String {
        let style: Date.FormatStyle
        switch group {
        case .today, .yesterday: style = .dateTime.hour().minute()
        case .thisWeek: style = .dateTime.weekday(.abbreviated).hour().minute()
        case .earlier: style = .dateTime.month(.abbreviated).day()
        }
        return item.capturedAt.formatted(style)
    }
}

/// A menu item that runs a closure, with its key shown from a `KeyCombo`.
@MainActor
final class ClosureMenuItem: NSMenuItem {
    private let handler: @MainActor () -> Void

    init(title: String, handler: @escaping @MainActor () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    @objc private func run() {
        handler()
    }

    /// Shows the combo next to the title. The grid handles the key itself,
    /// so this is display only.
    func setKeyCombo(_ combo: KeyCombo) {
        switch combo.key {
        case KeyCombo.Named.space: keyEquivalent = " "
        case KeyCombo.Named.delete: keyEquivalent = "\u{8}"
        case KeyCombo.Named.returnKey: keyEquivalent = "\r"
        default: keyEquivalent = combo.key
        }
        var mask: NSEvent.ModifierFlags = []
        if combo.modifiers.contains(.command) { mask.insert(.command) }
        if combo.modifiers.contains(.shift) { mask.insert(.shift) }
        if combo.modifiers.contains(.option) { mask.insert(.option) }
        if combo.modifiers.contains(.control) { mask.insert(.control) }
        keyEquivalentModifierMask = mask
    }
}
