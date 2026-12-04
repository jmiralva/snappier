import AppKit
@preconcurrency import KeyboardShortcuts
import SnappierCore

/// History: the panel that drops from the menu bar icon, with capture
/// buttons, the thumbnail grid, and a footer.
///
/// It is a non-activating panel, like the Editor, so it takes keys without
/// Snappier becoming the active app (macOS refuses that activation when the
/// user didn't start Snappier directly). It closes on Esc, on a click
/// anywhere else, and when another app comes forward.
@MainActor
final class HistoryController: NSObject, HistoryGridDelegate, NSSearchFieldDelegate {
    struct Actions {
        var captureArea: @MainActor () -> Void
        var captureWindow: @MainActor () -> Void
        var captureFullScreen: @MainActor () -> Void
        var captureText: @MainActor () -> Void
        var recordArea: @MainActor () -> Void
        var edit: @MainActor (URL) -> Void
        var pasteImage: @MainActor () -> Void
        var openSettings: @MainActor () -> Void
    }

    private static let width: CGFloat = 372
    private static let maxGridHeight: CGFloat = 470
    private static let topBarHeight: CGFloat = 58
    private static let searchHeight: CGFloat = 36
    private static let footerHeight: CGFloat = 34

    private var library: Library
    private let statusItem: NSStatusItem
    private let actions: Actions
    private let indexer: TextIndexer
    private var allItems: [CaptureItem] = []
    private let searchField = NSSearchField()
    private lazy var watcher = LibraryWatcher(folder: library.folder) { [weak self] in self?.reload() }

    private var panel: HistoryPanel?
    private var captureButtons: [(button: NSButton, title: String, shortcut: KeyboardShortcuts.Name)] = []
    private let grid = HistoryGridView()
    private let scrollView = NSScrollView()
    private let countLabel = NSTextField(labelWithString: "")
    private var monitors: [Any] = []
    private var activationObserver: NSObjectProtocol?
    private var dayChangeObserver: NSObjectProtocol?
    /// Search is counted at most once per visit (never what was typed).
    private var searchCountedThisVisit = false

    init(library: Library, statusItem: NSStatusItem, indexer: TextIndexer, actions: Actions) {
        self.library = library
        self.statusItem = statusItem
        self.indexer = indexer
        self.actions = actions
        super.init()
        grid.delegate = self
        indexer.onProgress = { [weak self] in self?.indexDidProgress() }
    }

    var isOpen: Bool { panel?.isVisible == true }

    /// Points History at a new Library folder (changed in Settings).
    func setLibrary(_ library: Library) {
        let wasWatching = isOpen
        watcher.stop()
        self.library = library
        watcher = LibraryWatcher(folder: library.folder) { [weak self] in self?.reload() }
        if wasWatching {
            try? library.ensureFolderExists()
            watcher.start()
            reload()
        }
    }

    func toggle() {
        isOpen ? close() : open()
    }

    func open() {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        try? library.ensureFolderExists()
        searchField.stringValue = ""
        searchCountedThisVisit = false
        updateShortcutHints()
        reload()
        position(panel)
        panel.orderFrontRegardless()
        panel.makeKey()
        panel.makeFirstResponder(grid)
        statusItem.button?.highlight(true)
        watcher.start()
        installDismissMonitors()
        grid.refreshHoverFromMouse()
        Analytics.track(.historyOpened)
        Log.history.info("History opened with \(self.grid.items.count, privacy: .public) Capture(s)")
    }

    func close() {
        guard let panel, panel.isVisible else { return }
        panel.orderOut(nil)
        statusItem.button?.highlight(false)
        watcher.stop()
        removeDismissMonitors()
        Log.history.info("History closed")
    }

    /// Shortcuts can change in Settings, so hints are refreshed on every open.
    private func updateShortcutHints() {
        searchField.placeholderString = KeymapStore.history.combo(for: .find).map { "Search text in captures (\($0.displayString))" } ?? "Search text in captures"
        for item in captureButtons {
            item.button.toolTip = Shortcuts.displayString(for: item.shortcut).map { "\(item.title) (\($0))" } ?? item.title
        }
    }

    @objc private func openSettings() {
        close()
        actions.openSettings()
    }

    /// Lists the Library again and resizes the panel to fit.
    func reload() {
        allItems = library.items()
        indexer.update(with: allItems)
        applyFilter()
    }

    private var query: String {
        searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Shows every Capture, or those whose text matches the search.
    private func applyFilter() {
        let query = self.query
        let shown = query.isEmpty ? allItems : indexer.search(query, in: allItems)
        grid.emptyMessage = query.isEmpty
            ? ("No captures yet", "Screenshots you take show up here.")
            : ("No matches", indexer.pendingCount > 0 ? "Still reading text in \(indexer.pendingCount) screenshot(s)…" : "No screenshot contains \u{201C}\(query)\u{201D}.")
        grid.setItems(shown)
        updateCountLabel(shown: shown.count)
        guard let panel else { return }
        let wasVisible = panel.isVisible
        layoutContent(in: panel)
        if wasVisible { position(panel) }
        grid.refreshHoverFromMouse()
    }

    private func updateCountLabel(shown: Int) {
        let total = allItems.count
        var text = query.isEmpty
            ? (total == 1 ? "1 capture" : "\(total) captures")
            : "\(shown) of \(total)"
        if indexer.pendingCount > 0 { text += " · reading text…" }
        if let days = Preferences().activeAutoDeleteDays {
            text += " · Auto-delete: \(AutoDelete.periodText(days: days))"
        }
        countLabel.stringValue = text
        countLabel.sizeToFit()
    }

    private func indexDidProgress() {
        guard isOpen else { return }
        if query.isEmpty {
            updateCountLabel(shown: allItems.count)
        } else {
            applyFilter()
        }
    }

    // MARK: Search field

    func controlTextDidChange(_ obj: Notification) {
        applyFilter()
        countSearch()
    }

    private func countSearch() {
        guard !searchCountedThisVisit, !query.isEmpty else { return }
        searchCountedThisVisit = true
        Analytics.track(.historySearched)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.cancelOperation(_:)):
            // Esc clears the search, then closes.
            if searchField.stringValue.isEmpty {
                close()
            } else {
                searchField.stringValue = ""
                applyFilter()
            }
            return true
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.moveDown(_:)):
            // Back to the grid, where the History keys work.
            panel?.makeFirstResponder(grid)
            return true
        default:
            return false
        }
    }

    // MARK: Building the panel

    private func makePanel() -> HistoryPanel {
        let panel = HistoryPanel(
            contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 300),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.onEscape = { [weak self] in self?.close() }

        let background = NSVisualEffectView()
        background.material = .popover
        background.state = .active
        background.blendingMode = .behindWindow
        background.wantsLayer = true
        background.layer?.cornerRadius = 12
        background.layer?.masksToBounds = true
        background.layer?.borderWidth = 0.5
        background.layer?.borderColor = NSColor.white.withAlphaComponent(0.12).cgColor
        panel.contentView = background

        let buttons = NSStackView(views: [
            captureButton("Area", symbol: "rectangle.dashed", action: #selector(captureArea), shortcut: .captureArea),
            captureButton("Window", symbol: "macwindow", action: #selector(captureWindow), shortcut: .captureWindow),
            captureButton("Full screen", symbol: "display", action: #selector(captureFullScreen), shortcut: .captureFullScreen),
            captureButton("Record", symbol: "record.circle", action: #selector(recordArea), shortcut: .recordArea),
            captureButton("Text", symbol: "text.viewfinder", action: #selector(captureText), shortcut: .captureText),
        ])
        buttons.orientation = .horizontal
        buttons.distribution = .fillEqually
        buttons.spacing = 8
        buttons.identifier = NSUserInterfaceItemIdentifier("buttons")
        background.addSubview(buttons)

        searchField.delegate = self
        searchField.sendsSearchStringImmediately = true
        searchField.controlSize = .regular
        searchField.focusRingType = .none
        background.addSubview(searchField)

        let topDivider = divider(id: "topDivider")
        background.addSubview(topDivider)

        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.documentView = grid
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(gridDidScroll), name: NSView.boundsDidChangeNotification, object: scrollView.contentView
        )
        background.addSubview(scrollView)

        background.addSubview(divider(id: "bottomDivider"))

        countLabel.font = .systemFont(ofSize: 11)
        countLabel.textColor = .tertiaryLabelColor
        background.addSubview(countLabel)

        let quit = NSButton(title: "Quit Snappier", target: NSApp, action: #selector(NSApplication.terminate(_:)))
        quit.isBordered = false
        quit.font = .systemFont(ofSize: 11)
        quit.contentTintColor = .secondaryLabelColor
        quit.identifier = NSUserInterfaceItemIdentifier("quit")
        background.addSubview(quit)

        let settings = NSButton(title: "Settings…", target: self, action: #selector(openSettings))
        settings.isBordered = false
        settings.font = .systemFont(ofSize: 11)
        settings.contentTintColor = .secondaryLabelColor
        settings.identifier = NSUserInterfaceItemIdentifier("settings")
        background.addSubview(settings)

        // Captures from the previous day move to Yesterday at midnight.
        dayChangeObserver = NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        return panel
    }

    private func captureButton(_ title: String, symbol: String, action: Selector, shortcut: KeyboardShortcuts.Name) -> NSButton {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 16, weight: .regular)) ?? NSImage()
        let button = HoverButton(title: title, image: image, target: self, action: action)
        button.imagePosition = .imageAbove
        button.isBordered = false
        button.font = .systemFont(ofSize: 11)
        button.contentTintColor = .labelColor
        captureButtons.append((button, title, shortcut))
        return button
    }

    private func divider(id: String) -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        box.identifier = NSUserInterfaceItemIdentifier(id)
        return box
    }

    /// Frames everything for the current grid height, top to bottom.
    private func layoutContent(in panel: NSPanel) {
        guard let content = panel.contentView else { return }
        let width = Self.width
        grid.frame.size.width = width
        let gridHeight = min(Self.maxGridHeight, max(150, grid.contentHeight))
        let height = Self.topBarHeight + Self.searchHeight + 1 + gridHeight + 1 + Self.footerHeight
        var frame = panel.frame
        frame.origin.y += frame.height - height
        frame.size = NSSize(width: width, height: height)
        panel.setFrame(frame, display: false)

        func view(_ id: String) -> NSView? { content.subviews.first { $0.identifier?.rawValue == id } }
        // AppKit's origin is bottom-left; lay out from the top down.
        var y = height
        y -= Self.topBarHeight
        view("buttons")?.frame = NSRect(x: 10, y: y + 6, width: width - 20, height: 46)
        y -= Self.searchHeight
        searchField.frame = NSRect(x: 12, y: y + 8, width: width - 24, height: 24)
        y -= 1
        view("topDivider")?.frame = NSRect(x: 0, y: y, width: width, height: 1)
        y -= gridHeight
        scrollView.frame = NSRect(x: 0, y: y, width: width, height: gridHeight)
        grid.frame = NSRect(x: 0, y: 0, width: width, height: max(gridHeight, grid.contentHeight))
        y -= 1
        view("bottomDivider")?.frame = NSRect(x: 0, y: y, width: width, height: 1)
        countLabel.sizeToFit()
        countLabel.frame.origin = NSPoint(x: 14, y: (Self.footerHeight - countLabel.frame.height) / 2)
        if let quit = view("quit") as? NSButton {
            quit.sizeToFit()
            quit.frame.origin = NSPoint(x: width - 12 - quit.frame.width, y: (Self.footerHeight - quit.frame.height) / 2)
            if let settings = view("settings") as? NSButton {
                settings.sizeToFit()
                settings.frame.origin = NSPoint(x: quit.frame.minX - 14 - settings.frame.width, y: quit.frame.minY)
            }
        }
    }

    /// Just under the menu bar icon, kept on its screen.
    private func position(_ panel: NSPanel) {
        guard let button = statusItem.button, let buttonWindow = button.window else { return }
        let anchor = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = buttonWindow.screen ?? NSScreen.main
        var origin = NSPoint(x: anchor.midX - panel.frame.width / 2, y: anchor.minY - 4 - panel.frame.height)
        if let visible = screen?.visibleFrame {
            origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - 8 - panel.frame.width)
            origin.y = max(origin.y, visible.minY + 8)
        }
        panel.setFrameOrigin(origin)
    }

    @objc private func gridDidScroll() {
        grid.refreshHoverFromMouse()
    }

    // MARK: Closing on outside clicks

    private func installDismissMonitors() {
        removeDismissMonitors()
        // Clicks in other apps (the status item click is ours and toggles instead).
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }) {
            monitors.append(global)
        }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                if app != NSRunningApplication.current { self?.close() }
            }
        }
    }

    private func removeDismissMonitors() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
        activationObserver = nil
    }

    // MARK: Actions

    @objc private func captureArea() { closeThen(actions.captureArea) }
    @objc private func captureWindow() { closeThen(actions.captureWindow) }
    @objc private func captureFullScreen() { closeThen(actions.captureFullScreen) }
    @objc private func captureText() { closeThen(actions.captureText) }
    @objc private func recordArea() { closeThen(actions.recordArea) }

    /// Closes first so History isn't in the Capture or under the Editor.
    private func closeThen(_ action: @escaping @MainActor () -> Void) {
        close()
        Task { @MainActor in
            // Let the window server drop the panel before a full-screen capture.
            try? await Task.sleep(for: .milliseconds(60))
            action()
        }
    }

    func historyGrid(_ grid: HistoryGridView, copy url: URL) {
        let copied: Bool
        switch CaptureKind(fileExtension: url.pathExtension) {
        case .recording:
            copied = Clipboard.copyFile(url)
        default:
            if let data = try? Data(contentsOf: url) {
                copied = Clipboard.copyImage(pngData: data)
            } else {
                copied = false
            }
        }
        if copied {
            grid.flash("Copied", on: url)
            Log.history.info("Copied \(url.lastPathComponent, privacy: .public)")
        } else {
            Log.history.error("Could not copy \(url.lastPathComponent, privacy: .public)")
            NSSound.beep()
            reload()
        }
    }

    func historyGrid(_ grid: HistoryGridView, edit url: URL) {
        guard CaptureKind(fileExtension: url.pathExtension) == .screenshot else {
            // Recordings have no Editor: open them in the default player.
            close()
            NSWorkspace.shared.open(url)
            return
        }
        closeThen { [actions] in actions.edit(url) }
    }

    func historyGrid(_ grid: HistoryGridView, trash urls: [URL]) {
        var failed = 0
        for url in urls {
            do {
                try library.moveToTrash(url)
            } catch {
                failed += 1
                Log.history.error("Could not move \(url.lastPathComponent, privacy: .public) to the Trash: \(error.localizedDescription, privacy: .public)")
            }
        }
        Log.history.info("Moved \(urls.count - failed, privacy: .public) Capture(s) to the Trash")
        if failed > 0 { NSSound.beep() }
        reload()
    }

    func historyGrid(_ grid: HistoryGridView, setKept kept: Bool, for url: URL) {
        do {
            try KeptMarker.setKept(kept, for: url)
            grid.setKept(kept, for: url)
            grid.flash(kept ? "Kept" : "Not kept", on: url)
            Log.history.info("\(kept ? "Kept" : "Stopped keeping", privacy: .public) \(url.lastPathComponent, privacy: .public)")
        } catch {
            Log.history.error("Could not change Keep for \(url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
            NSSound.beep()
        }
    }

    func historyGrid(_ grid: HistoryGridView, showInFinder url: URL) {
        close()
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func historyGrid(_ grid: HistoryGridView, copyText url: URL) {
        grid.flash("Reading text…", on: url)
        Task {
            let text = await indexer.text(for: url) ?? ""
            if text.isEmpty {
                grid.flash("No text found", on: url)
            } else if Clipboard.copyText(text) {
                grid.flash("Text copied", on: url)
                Log.history.info("Copied \(text.count, privacy: .public) characters of text from \(url.lastPathComponent, privacy: .public)")
            } else {
                NSSound.beep()
            }
        }
    }

    func historyGridFind(_ grid: HistoryGridView) {
        panel?.makeFirstResponder(searchField)
    }

    func historyGridPaste(_ grid: HistoryGridView) {
        // Nothing to paste: stay open rather than close for nothing.
        guard Clipboard.hasImage else {
            Log.history.info("Paste: no image on the clipboard")
            return NSSound.beep()
        }
        closeThen(actions.pasteImage)
    }

    func historyGridClose(_ grid: HistoryGridView) {
        close()
    }

    // MARK: Debug bridge

    func debugScroll(toY y: CGFloat?) {
        let target = y ?? (grid.frame.height - scrollView.contentView.bounds.height)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: max(0, target)))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    func debugSearch(_ text: String) {
        searchField.stringValue = text
        applyFilter()
        countSearch()
    }

    func logDebugState() {
        Log.history.info("History state: open=\(self.isOpen, privacy: .public) items=\(self.grid.items.count, privacy: .public) hovered=\(self.grid.hovered?.lastPathComponent ?? "none", privacy: .public) selected=\(self.grid.selection.urls.count, privacy: .public) kept=\(self.grid.kept.count, privacy: .public) footer=\(self.countLabel.stringValue, privacy: .public) frame=\(NSStringFromRect(self.panel?.frame ?? .zero), privacy: .public) key=\(self.panel?.isKeyWindow ?? false, privacy: .public) first=\(self.items.map(\.url.lastPathComponent).prefix(3).joined(separator: " | "), privacy: .public)")
    }

    private var items: [CaptureItem] { grid.items }

    /// Logs the hovered Capture's context menu, or runs the item titled `pick`.
    func debugContextMenu(pick: String?) {
        guard let url = grid.hovered else { return Log.history.info("History menu: nothing hovered") }
        let menu = grid.contextMenu(for: url)
        let titles = menu.items.map { $0.isSeparatorItem ? "—" : "\($0.title) [\($0.keyEquivalentModifierMask.contains(.command) ? "⌘" : "")\($0.keyEquivalent)]" }
        Log.history.info("History menu: \(titles.joined(separator: ", "), privacy: .public)")
        if let pick, let item = menu.items.first(where: { $0.title == pick }), let index = menu.items.firstIndex(of: item) {
            menu.performActionForItem(at: index)
        }
    }
}

/// A borderless button that shows a soft background while hovered.
final class HoverButton: NSButton {
    private var hovering = false { didSet { needsDisplay = true } }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    override func draw(_ dirtyRect: NSRect) {
        if hovering || isHighlighted {
            NSColor.labelColor.withAlphaComponent(isHighlighted ? 0.14 : 0.08).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 1), xRadius: 7, yRadius: 7).fill()
        }
        super.draw(dirtyRect)
    }
}

/// The History window: key without activating Snappier.
final class HistoryPanel: NSPanel {
    var onEscape: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override init(contentRect: NSRect, styleMask style: NSWindow.StyleMask, backing backingStoreType: NSWindow.BackingStoreType, defer flag: Bool) {
        super.init(contentRect: contentRect, styleMask: style, backing: backingStoreType, defer: flag)
        isFloatingPanel = true
        level = .popUpMenu
        becomesKeyOnlyIfNeeded = false
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        acceptsMouseMovedEvents = true
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient]
        animationBehavior = .utilityWindow
    }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}
