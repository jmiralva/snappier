import Foundation

/// The five groups shortcuts are listed and checked in. A key may repeat
/// across groups (`C` copies in History and crops in the Editor), never
/// within one.
public enum ShortcutGroup: String, CaseIterable, Sendable {
    case global, overlay, editor, history, recording

    public var title: String {
        switch self {
        case .global: "Global"
        case .overlay: "Capture overlay"
        case .editor: "Editor"
        case .history: "History"
        case .recording: "Recording"
        }
    }

    /// Global and Recording shortcuts work in every app, so they need a
    /// modifier other than Shift; keys inside Snappier's windows don't.
    public var requiresModifier: Bool {
        self == .global || self == .recording
    }
}

/// Why a key can't be used for a shortcut.
public enum ShortcutProblem: Equatable, Sendable {
    /// Esc always cancels or closes, so there's always a way out.
    case escapeIsReserved
    /// A system-wide shortcut without ⌘, ⌥, or ⌃ would swallow ordinary typing.
    case needsModifier

    public var message: String {
        switch self {
        case .escapeIsReserved: "Esc always cancels, so it can't be a shortcut."
        case .needsModifier: "Add ⌘, ⌥, or ⌃: this shortcut works in every app."
        }
    }
}

public enum ShortcutRules {
    /// The reason `key` with `modifiers` can't be a shortcut in `group`, or
    /// nil if it can.
    public static func problem(key: String, modifiers: KeyCombo.Modifiers, in group: ShortcutGroup) -> ShortcutProblem? {
        if key.lowercased() == KeyCombo.Named.escape { return .escapeIsReserved }
        if group.requiresModifier, modifiers.isDisjoint(with: [.command, .option, .control]) {
            return .needsModifier
        }
        return nil
    }

    /// The other action in the same group already bound to `key`, if any.
    /// Actions are checked in `order` so the answer is stable.
    public static func owner<Action: Hashable, Key: Equatable>(
        of key: Key,
        in bindings: [Action: Key],
        excluding action: Action,
        order: [Action]
    ) -> Action? {
        order.first { $0 != action && bindings[$0] == key }
    }
}

extension Keymap where Action: RawRepresentable<String> & CaseIterable {
    /// What differs from `defaults`, keyed by action name. A nil value
    /// means the person cleared the key ("not set").
    public func overrides(relativeTo defaults: Keymap) -> [String: KeyCombo?] {
        var result: [String: KeyCombo?] = [:]
        for action in Action.allCases where combo(for: action) != defaults.combo(for: action) {
            result[action.rawValue] = .some(combo(for: action))
        }
        return result
    }

    /// `defaults` with saved `overrides` applied. Unknown action names (from
    /// an older or newer Snappier) are ignored.
    public static func restoring(_ overrides: [String: KeyCombo?], over defaults: Keymap) -> Keymap {
        var keymap = defaults
        for (name, combo) in overrides {
            guard let action = Action(rawValue: name) else { continue }
            keymap.bind(action, to: combo)
        }
        return keymap
    }
}

/// Reads and writes keymap overrides as JSON, so cleared keys survive as `null`.
public enum KeymapCoding {
    public static func encode(_ overrides: [String: KeyCombo?]) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try? encoder.encode(overrides)
    }

    public static func decode(_ data: Data?) -> [String: KeyCombo?] {
        guard let data else { return [:] }
        return (try? JSONDecoder().decode([String: KeyCombo?].self, from: data)) ?? [:]
    }
}

// MARK: - Titles shown in Settings

extension EditorAction {
    public var title: String {
        switch self {
        case .toolSelect: "Select tool"
        case .toolRectangle: "Rectangle"
        case .toolArrow: "Arrow"
        case .toolPen: "Pen"
        case .toolText: "Text"
        case .toolHighlighter: "Highlighter"
        case .toolMarker: "Marker"
        case .toolBlur: "Blur"
        case .toolCrop: "Crop"
        case .color1: "Red"
        case .color2: "Orange"
        case .color3: "Yellow"
        case .color4: "Green"
        case .color5: "Blue"
        case .color6: "Black"
        case .thinner: "Thinner line"
        case .thicker: "Thicker line"
        case .copyAndClose: "Copy and close"
        case .copyAndCloseAlternate: "Copy and close (second key)"
        case .undo: "Undo"
        case .redo: "Redo"
        case .redoAlternate: "Redo (second key)"
        case .deleteSelection: "Delete Annotation"
        case .deleteSelectionForward: "Delete Annotation (second key)"
        case .copyText: "Copy Text"
        }
    }
}

extension HistoryAction {
    public var title: String {
        switch self {
        case .edit: "Edit"
        case .copy: "Copy"
        case .trash: "Move to Trash"
        case .keep: "Keep (never auto-delete)"
        case .toggleSelection: "Select or deselect"
        case .selectAll: "Select all"
        case .trashSelected: "Move selected to Trash"
        case .paste: "Paste image as a Capture"
        case .find: "Search"
        }
    }
}

extension OverlayAction {
    public var title: String {
        switch self {
        case .screenshotMode: "Screenshot mode"
        case .recordingMode: "Recording mode"
        case .toggleMic: "Microphone on or off"
        case .wholeDisplay: "Capture the whole display"
        }
    }
}
