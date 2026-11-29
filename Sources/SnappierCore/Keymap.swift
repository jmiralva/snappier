import Foundation

/// A key plus modifiers, independent of AppKit so it can be stored and tested.
/// `key` is the lowercased character the key types without modifiers
/// (`"r"`, `"1"`, `"["`), or a named key (see `KeyCombo.Named`).
public struct KeyCombo: Hashable, Codable, Sendable {
    public struct Modifiers: OptionSet, Hashable, Codable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let command = Modifiers(rawValue: 1 << 0)
        public static let shift = Modifiers(rawValue: 1 << 1)
        public static let option = Modifiers(rawValue: 1 << 2)
        public static let control = Modifiers(rawValue: 1 << 3)
    }

    /// Names for keys that don't type a character.
    public enum Named {
        public static let returnKey = "return"
        public static let delete = "delete"
        public static let forwardDelete = "forwarddelete"
        public static let escape = "escape"
        public static let space = "space"
    }

    public var key: String
    public var modifiers: Modifiers

    public init(_ key: String, _ modifiers: Modifiers = []) {
        self.key = key.lowercased()
        self.modifiers = modifiers
    }

    /// How the key appears in tooltips and menus, e.g. `⌘⇧Z`, `R`, `Return`.
    public var displayString: String {
        var s = ""
        if modifiers.contains(.control) { s += "⌃" }
        if modifiers.contains(.option) { s += "⌥" }
        if modifiers.contains(.shift) { s += "⇧" }
        if modifiers.contains(.command) { s += "⌘" }
        switch key {
        case Named.returnKey: s += "Return"
        case Named.delete: s += "Delete"
        case Named.forwardDelete: s += "⌦"
        case Named.escape: s += "Esc"
        case Named.space: s += "Space"
        default: s += key.uppercased()
        }
        return s
    }
}

/// Editor actions that have a key. Every in-app key is looked up through a
/// `Keymap` by action, never compared to a literal, so keys can be rebound later.
public enum EditorAction: String, CaseIterable, Codable, Sendable {
    case toolSelect, toolRectangle, toolArrow, toolPen, toolText
    case toolHighlighter, toolMarker, toolBlur, toolCrop
    case color1, color2, color3, color4, color5, color6
    case thinner, thicker
    case copyAndClose, copyAndCloseAlternate
    case undo, redo, redoAlternate
    case deleteSelection, deleteSelectionForward
    case copyText
}

/// Maps key combos to actions for one group of shortcuts.
public struct Keymap<Action: Hashable & Sendable>: Sendable {
    public private(set) var bindings: [Action: KeyCombo]

    public init(_ bindings: [Action: KeyCombo]) {
        self.bindings = bindings
    }

    public func action(for combo: KeyCombo) -> Action? {
        bindings.first { $0.value == combo }?.key
    }

    public func combo(for action: Action) -> KeyCombo? {
        bindings[action]
    }

    public mutating func bind(_ action: Action, to combo: KeyCombo?) {
        bindings[action] = combo
    }
}

extension Keymap where Action == EditorAction {
    /// The defaults from the spec.
    public static let editorDefaults = Keymap([
        .toolSelect: KeyCombo("v"),
        .toolRectangle: KeyCombo("r"),
        .toolArrow: KeyCombo("a"),
        .toolPen: KeyCombo("p"),
        .toolText: KeyCombo("t"),
        .toolHighlighter: KeyCombo("h"),
        .toolMarker: KeyCombo("n"),
        .toolBlur: KeyCombo("o"),
        .toolCrop: KeyCombo("c"),
        .color1: KeyCombo("1"),
        .color2: KeyCombo("2"),
        .color3: KeyCombo("3"),
        .color4: KeyCombo("4"),
        .color5: KeyCombo("5"),
        .color6: KeyCombo("6"),
        .thinner: KeyCombo("["),
        .thicker: KeyCombo("]"),
        .copyAndClose: KeyCombo("c", .command),
        .copyAndCloseAlternate: KeyCombo(KeyCombo.Named.returnKey),
        .undo: KeyCombo("z", .command),
        .redo: KeyCombo("z", [.command, .shift]),
        .redoAlternate: KeyCombo("y", .command),
        .deleteSelection: KeyCombo(KeyCombo.Named.delete),
        .deleteSelectionForward: KeyCombo(KeyCombo.Named.forwardDelete),
        .copyText: KeyCombo("t", .command),
    ])
}

extension EditorAction {
    /// The color an action picks, for `color1`…`color6`.
    public var color: AnnotationColor? {
        switch self {
        case .color1: .red
        case .color2: .orange
        case .color3: .yellow
        case .color4: .green
        case .color5: .blue
        case .color6: .black
        default: nil
        }
    }
}
