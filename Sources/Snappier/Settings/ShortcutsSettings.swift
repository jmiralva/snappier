import AppKit
@preconcurrency import KeyboardShortcuts
import SnappierCore
import SwiftUI

/// One action in Settings › Shortcuts.
struct ShortcutRow: Identifiable, Equatable {
    enum Kind: Equatable {
        case global(KeyboardShortcuts.Name)
        case overlay(OverlayAction)
        case editor(EditorAction)
        case history(HistoryAction)
    }

    let kind: Kind
    let group: ShortcutGroup
    let title: String
    var display: String?
    var isDefault: Bool

    var id: String {
        switch kind {
        case .global(let name): "\(group.rawValue).\(name.rawValue)"
        case .overlay(let action): "overlay.\(action.rawValue)"
        case .editor(let action): "editor.\(action.rawValue)"
        case .history(let action): "history.\(action.rawValue)"
        }
    }
}

/// A key someone typed into a recorder, before it's saved.
enum ShortcutCandidate: Equatable {
    case inApp(KeyCombo)
    case global(KeyboardShortcuts.Shortcut)

    var displayString: String {
        switch self {
        case .inApp(let combo): combo.displayString
        case .global(let shortcut): shortcut.displayString
        }
    }
}

/// What a row shows under it after a key is typed, until it's resolved.
enum ShortcutNotice: Equatable {
    case problem(String)
    /// The key belongs to another action in the group; Replace clears that one.
    case conflict(candidate: ShortcutCandidate, ownerID: String, ownerTitle: String)
    /// macOS or another app uses the key; it can be saved anyway.
    case takenElsewhere(candidate: ShortcutCandidate)
}

@MainActor
final class ShortcutsModel: ObservableObject {
    @Published private(set) var sections: [(group: ShortcutGroup, rows: [ShortcutRow])] = []
    @Published private(set) var notices: [String: ShortcutNotice] = [:]
    var onLayoutChange: (@MainActor () -> Void)?

    private var observer: NSObjectProtocol?

    init() {
        reload()
        observer = NotificationCenter.default.addObserver(forName: KeymapStore.didChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
    }

    func reload() {
        func global(_ list: [GlobalShortcut], _ group: ShortcutGroup) -> [ShortcutRow] {
            list.map { item in
                let current = Shortcuts.shortcut(for: item.name)
                return ShortcutRow(kind: .global(item.name), group: group, title: item.title,
                                   display: current?.displayString, isDefault: current == item.name.defaultShortcut)
            }
        }
        let overlay = KeymapStore.overlay, editor = KeymapStore.editor, history = KeymapStore.history
        sections = [
            (.global, global(GlobalShortcut.global, .global)),
            (.overlay, OverlayAction.allCases.map {
                ShortcutRow(kind: .overlay($0), group: .overlay, title: $0.title, display: overlay.combo(for: $0)?.displayString,
                            isDefault: overlay.combo(for: $0) == Keymap.overlayDefaults.combo(for: $0))
            }),
            (.editor, EditorAction.allCases.map {
                ShortcutRow(kind: .editor($0), group: .editor, title: $0.title, display: editor.combo(for: $0)?.displayString,
                            isDefault: editor.combo(for: $0) == Keymap.editorDefaults.combo(for: $0))
            }),
            (.history, HistoryAction.allCases.map {
                ShortcutRow(kind: .history($0), group: .history, title: $0.title, display: history.combo(for: $0)?.displayString,
                            isDefault: history.combo(for: $0) == Keymap.historyDefaults.combo(for: $0))
            }),
            (.recording, global(GlobalShortcut.recording, .recording)),
        ]
    }

    var allRows: [ShortcutRow] { sections.flatMap(\.rows) }

    var isEverythingDefault: Bool { allRows.allSatisfy(\.isDefault) }

    func row(_ id: String) -> ShortcutRow? { allRows.first { $0.id == id } }

    // MARK: - Recording a key

    /// A key typed into the recorder for `rowID`.
    func record(_ event: NSEvent, for rowID: String) {
        guard let row = row(rowID) else { return }
        let combo = KeyCombo(event: event)
        setNotice(nil, for: rowID)
        if let problem = ShortcutRules.problem(key: combo.key, modifiers: combo.modifiers, in: row.group) {
            setNotice(.problem(problem.message), for: rowID)
            return
        }
        let candidate: ShortcutCandidate
        if case .global = row.kind {
            guard let shortcut = KeyboardShortcuts.Shortcut(event: event) else {
                setNotice(.problem("That key can't be a shortcut."), for: rowID)
                return
            }
            candidate = .global(shortcut)
        } else {
            candidate = .inApp(combo)
        }
        if let owner = owner(of: candidate, excluding: row) {
            setNotice(.conflict(candidate: candidate, ownerID: owner.id, ownerTitle: owner.title), for: rowID)
            return
        }
        if case .global(let shortcut) = candidate, Shortcuts.isTakenElsewhere(shortcut) {
            setNotice(.takenElsewhere(candidate: candidate), for: rowID)
            return
        }
        apply(candidate, to: row)
    }

    /// Replace: the other action becomes not set, this one takes the key.
    func replace(_ rowID: String) {
        guard case .conflict(let candidate, let ownerID, _)? = notices[rowID],
              let owner = self.row(ownerID), let row = self.row(rowID) else { return }
        setNotice(nil, for: rowID)
        apply(nil, to: owner)
        if case .global(let shortcut) = candidate, Shortcuts.isTakenElsewhere(shortcut) {
            setNotice(.takenElsewhere(candidate: candidate), for: rowID)
            return
        }
        apply(candidate, to: row)
    }

    func saveAnyway(_ rowID: String) {
        guard case .takenElsewhere(let candidate)? = notices[rowID], let row = row(rowID) else { return }
        setNotice(nil, for: rowID)
        apply(candidate, to: row)
    }

    func dismissNotice(_ rowID: String) {
        setNotice(nil, for: rowID)
    }

    func clear(_ rowID: String) {
        guard let row = row(rowID) else { return }
        setNotice(nil, for: rowID)
        apply(nil, to: row)
    }

    /// Back to the default key. If another action in the group took that
    /// key since, it shows the same conflict prompt as typing it.
    func reset(_ rowID: String) {
        guard let row = row(rowID) else { return }
        setNotice(nil, for: rowID)
        guard let candidate = defaultCandidate(for: row) else {
            apply(nil, to: row)
            return
        }
        if let owner = owner(of: candidate, excluding: row) {
            setNotice(.conflict(candidate: candidate, ownerID: owner.id, ownerTitle: owner.title), for: rowID)
            return
        }
        apply(candidate, to: row)
    }

    func resetAll() {
        notices = [:]
        for item in GlobalShortcut.global + GlobalShortcut.recording {
            Shortcuts.set(item.name.defaultShortcut, for: item.name)
        }
        KeymapStore.setOverlay(.overlayDefaults)
        KeymapStore.setEditor(.editorDefaults)
        KeymapStore.setHistory(.historyDefaults)
        Log.app.info("Shortcuts reset to defaults")
        onLayoutChange?()
    }

    // MARK: - Helpers

    private func setNotice(_ notice: ShortcutNotice?, for rowID: String) {
        guard notices[rowID] != notice else { return }
        notices[rowID] = notice
        onLayoutChange?()
    }

    private func defaultCandidate(for row: ShortcutRow) -> ShortcutCandidate? {
        switch row.kind {
        case .global(let name): name.defaultShortcut.map { .global($0) }
        case .overlay(let action): Keymap.overlayDefaults.combo(for: action).map { .inApp($0) }
        case .editor(let action): Keymap.editorDefaults.combo(for: action).map { .inApp($0) }
        case .history(let action): Keymap.historyDefaults.combo(for: action).map { .inApp($0) }
        }
    }

    private func owner(of candidate: ShortcutCandidate, excluding row: ShortcutRow) -> ShortcutRow? {
        let rows = sections.first { $0.group == row.group }?.rows ?? []
        switch candidate {
        case .global(let shortcut):
            var bindings: [String: KeyboardShortcuts.Shortcut] = [:]
            for case let other in rows {
                if case .global(let name) = other.kind, let current = Shortcuts.shortcut(for: name) { bindings[other.id] = current }
            }
            let id = ShortcutRules.owner(of: shortcut, in: bindings, excluding: row.id, order: rows.map(\.id))
            return rows.first { $0.id == id }
        case .inApp(let combo):
            let bindings: [String: KeyCombo]
            switch row.kind {
            case .overlay: bindings = Dictionary(uniqueKeysWithValues: KeymapStore.overlay.bindings.map { ("overlay.\($0.key.rawValue)", $0.value) })
            case .editor: bindings = Dictionary(uniqueKeysWithValues: KeymapStore.editor.bindings.map { ("editor.\($0.key.rawValue)", $0.value) })
            case .history: bindings = Dictionary(uniqueKeysWithValues: KeymapStore.history.bindings.map { ("history.\($0.key.rawValue)", $0.value) })
            case .global: bindings = [:]
            }
            let id = ShortcutRules.owner(of: combo, in: bindings, excluding: row.id, order: rows.map(\.id))
            return rows.first { $0.id == id }
        }
    }

    private func apply(_ candidate: ShortcutCandidate?, to row: ShortcutRow) {
        switch (row.kind, candidate) {
        case (.global(let name), .global(let shortcut)?):
            Shortcuts.set(shortcut, for: name)
        case (.global(let name), nil):
            Shortcuts.set(nil, for: name)
        case (.overlay(let action), _):
            var keymap = KeymapStore.overlay
            keymap.bind(action, to: candidate?.combo)
            KeymapStore.setOverlay(keymap)
        case (.editor(let action), _):
            var keymap = KeymapStore.editor
            keymap.bind(action, to: candidate?.combo)
            KeymapStore.setEditor(keymap)
        case (.history(let action), _):
            var keymap = KeymapStore.history
            keymap.bind(action, to: candidate?.combo)
            KeymapStore.setHistory(keymap)
        default:
            return
        }
        Log.app.info("Shortcut \(row.id, privacy: .public) set to \(candidate?.displayString ?? "not set", privacy: .public)")
    }

    /// For the debug bridge.
    func debugState() -> String {
        // Notices and changed keys only: the full list is longer than a log line.
        "notices: [" + notices.map { "\($0.key): \($0.value)" }.joined(separator: "; ") + "] changed: "
            + allRows.filter { !$0.isDefault }.map { "\($0.id)=\($0.display ?? "-")" }.joined(separator: " ")
    }
}

private extension ShortcutCandidate {
    var combo: KeyCombo? {
        if case .inApp(let combo) = self { combo } else { nil }
    }
}

// MARK: - Views

struct ShortcutsSettingsView: View {
    @ObservedObject var model: ShortcutsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(model.sections, id: \.group) { section in
                        SettingsSection(section.group.title, footer: footer(for: section.group)) {
                            ForEach(Array(section.rows.enumerated()), id: \.element.id) { index, row in
                                if index > 0 { Divider() }
                                ShortcutRowView(row: row, notice: model.notices[row.id], model: model)
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            .frame(maxHeight: .infinity)
            HStack {
                Text("Esc always cancels or closes and can't be changed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Reset All") { model.resetAll() }
                    .disabled(model.isEverythingDefault)
            }
        }
    }

    private func footer(for group: ShortcutGroup) -> String? {
        switch group {
        case .global: "Work in every app. They need ⌘, ⌥, or ⌃."
        case .recording: "Works in every app while a Recording runs."
        default: nil
        }
    }
}

private struct ShortcutRowView: View {
    let row: ShortcutRow
    let notice: ShortcutNotice?
    let model: ShortcutsModel

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            HStack(spacing: 6) {
                Text(row.title)
                Spacer(minLength: 12)
                ShortcutRecorder(display: row.display, rowID: row.id) { event in
                    model.record(event, for: row.id)
                }
                .frame(width: 112, height: 22)
                Button { model.clear(row.id) } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless)
                    .disabled(row.display == nil)
                    .help("Clear")
                Button { model.reset(row.id) } label: { Image(systemName: "arrow.counterclockwise") }
                    .buttonStyle(.borderless)
                    .disabled(row.isDefault)
                    .help("Reset to default")
            }
            if let notice {
                noticeView(notice)
            }
        }
    }

    @ViewBuilder
    private func noticeView(_ notice: ShortcutNotice) -> some View {
        switch notice {
        case .problem(let message):
            HStack(spacing: 8) {
                Text(message).font(.caption).foregroundStyle(.red)
                Button("OK") { model.dismissNotice(row.id) }.controlSize(.small)
            }
        case .conflict(let candidate, _, let ownerTitle):
            HStack(spacing: 8) {
                Text("\(candidate.displayString) is already used by \(ownerTitle).")
                    .font(.caption)
                Button("Cancel") { model.dismissNotice(row.id) }.controlSize(.small)
                Button("Replace") { model.replace(row.id) }.controlSize(.small).keyboardShortcut(.defaultAction)
            }
        case .takenElsewhere(let candidate):
            HStack(spacing: 8) {
                Text("macOS or another app already uses \(candidate.displayString).")
                    .font(.caption)
                    .foregroundStyle(.orange)
                Button("Cancel") { model.dismissNotice(row.id) }.controlSize(.small)
                Button("Save Anyway") { model.saveAnyway(row.id) }.controlSize(.small)
            }
        }
    }
}

/// The recorder field: click it, then type a shortcut. Esc cancels.
struct ShortcutRecorder: NSViewRepresentable {
    let display: String?
    let rowID: String
    let onRecord: @MainActor (NSEvent) -> Void

    func makeNSView(context: Context) -> ShortcutRecorderField {
        let field = ShortcutRecorderField()
        field.onRecord = onRecord
        field.rowID = rowID
        field.display = display
        return field
    }

    func updateNSView(_ field: ShortcutRecorderField, context: Context) {
        field.onRecord = onRecord
        field.rowID = rowID
        field.display = display
    }
}

@MainActor
final class ShortcutRecorderField: NSView {
    var onRecord: (@MainActor (NSEvent) -> Void)?
    var rowID = ""
    var display: String? { didSet { needsDisplay = true } }
    private(set) var isRecording = false { didSet { needsDisplay = true } }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).fill()
    }

    override func mouseDown(with event: NSEvent) {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    func startRecording() {
        let became = window?.makeFirstResponder(self) ?? false
        isRecording = true
        Shortcuts.setPaused(true)
        Log.app.info("Recording a shortcut for \(self.rowID, privacy: .public) (first responder: \(became, privacy: .public))")
    }

    private func stopRecording() {
        guard isRecording else { return }
        isRecording = false
        Shortcuts.setPaused(false)
        Log.app.info("Stopped recording a shortcut for \(self.rowID, privacy: .public)")
    }

    override func resignFirstResponder() -> Bool {
        stopRecording()
        return super.resignFirstResponder()
    }

    /// Switching tabs or closing Settings mid-recording must turn global
    /// shortcuts back on.
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { stopRecording() }
        super.viewWillMove(toWindow: newWindow)
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else {
            // Space or Return starts recording, like pressing a button.
            if event.keyCode == 49 || event.keyCode == 36 { startRecording() } else { super.keyDown(with: event) }
            return
        }
        if event.keyCode == 53 { // Esc: cancel
            stopRecording()
            return
        }
        stopRecording()
        Log.app.info("Recorder \(self.rowID, privacy: .public) got key code \(event.keyCode, privacy: .public)")
        onRecord?(event)
    }

    /// While recording, ⌘-keys are the shortcut being typed, not menu commands.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isRecording, window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        keyDown(with: event)
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5)
        (isRecording ? NSColor.controlAccentColor.withAlphaComponent(0.12) : NSColor.controlBackgroundColor).setFill()
        path.fill()
        (isRecording ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        path.lineWidth = 1
        path.stroke()
        let text: String
        let color: NSColor
        if isRecording {
            text = "Type shortcut…"
            color = .secondaryLabelColor
        } else if let display {
            text = display
            color = .labelColor
        } else {
            text = "not set"
            color = .tertiaryLabelColor
        }
        let font = isRecording || display == nil ? NSFont.systemFont(ofSize: 12) : NSFont.systemFont(ofSize: 12, weight: .medium)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let size = (text as NSString).size(withAttributes: attributes)
        (text as NSString).draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2), withAttributes: attributes)
    }

    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { display.map { "Shortcut \($0)" } ?? "Shortcut not set" }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityPerformPress() -> Bool {
        startRecording()
        return true
    }
}
