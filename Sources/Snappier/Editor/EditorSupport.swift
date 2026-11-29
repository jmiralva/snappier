import AppKit
import SnappierCore

/// The Editor's tools, in toolbar order.
enum EditorTool: CaseIterable {
    case select, rectangle, arrow, pen, text, highlighter, marker, blur, crop

    /// Tools that can select, move, and resize Annotations already drawn.
    /// Text clicks edit text instead, and Crop works on the Crop.
    var canSelect: Bool { self != .text && self != .crop }

    var action: EditorAction {
        switch self {
        case .select: .toolSelect
        case .rectangle: .toolRectangle
        case .arrow: .toolArrow
        case .pen: .toolPen
        case .text: .toolText
        case .highlighter: .toolHighlighter
        case .marker: .toolMarker
        case .blur: .toolBlur
        case .crop: .toolCrop
        }
    }

    init?(action: EditorAction) {
        guard let tool = Self.allCases.first(where: { $0.action == action }) else { return nil }
        self = tool
    }

    var title: String {
        switch self {
        case .select: "Select"
        case .rectangle: "Rectangle"
        case .arrow: "Arrow"
        case .pen: "Pen"
        case .text: "Text"
        case .highlighter: "Highlighter"
        case .marker: "Marker"
        case .blur: "Blur"
        case .crop: "Crop"
        }
    }

    var symbolName: String {
        switch self {
        case .select: "cursorarrow"
        case .rectangle: "rectangle"
        case .arrow: "arrow.up.right"
        case .pen: "scribble"
        case .text: "textformat"
        case .highlighter: "highlighter"
        case .marker: "1.circle.fill"
        case .blur: "checkerboard.rectangle"
        case .crop: "crop"
        }
    }
}

extension KeyCombo {
    /// The combo an AppKit key event represents.
    init(event: NSEvent) {
        var modifiers: Modifiers = []
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.control) { modifiers.insert(.control) }
        let key: String
        switch event.keyCode {
        case 36, 76: key = Named.returnKey
        case 51: key = Named.delete
        case 117: key = Named.forwardDelete
        case 53: key = Named.escape
        case 49: key = Named.space
        default: key = (event.charactersIgnoringModifiers ?? "").lowercased()
        }
        self.init(key, modifiers)
    }
}

/// The shortcut store for in-app keys: the defaults plus whatever the
/// person changed in Settings, saved in UserDefaults. Everything reads keys
/// from here when it needs them, so changes apply without a relaunch.
@MainActor
enum KeymapStore {
    static let didChange = Notification.Name("KeymapStoreDidChange")

    private static let editorKey = "keymap.editor"
    private static let historyKey = "keymap.history"
    private static let overlayKey = "keymap.overlay"

    private(set) static var editor = load(editorKey, defaults: .editorDefaults)
    private(set) static var history = load(historyKey, defaults: .historyDefaults)
    private(set) static var overlay = load(overlayKey, defaults: .overlayDefaults)

    static func setEditor(_ keymap: Keymap<EditorAction>) {
        editor = keymap
        save(keymap, defaults: .editorDefaults, key: editorKey)
    }

    static func setHistory(_ keymap: Keymap<HistoryAction>) {
        history = keymap
        save(keymap, defaults: .historyDefaults, key: historyKey)
    }

    static func setOverlay(_ keymap: Keymap<OverlayAction>) {
        overlay = keymap
        save(keymap, defaults: .overlayDefaults, key: overlayKey)
    }

    /// "Rectangle (R)", or just the title when the action has no key.
    static func tooltip(_ title: String, for action: EditorAction) -> String {
        guard let combo = editor.combo(for: action) else { return title }
        return "\(title) (\(combo.displayString))"
    }

    private static func load<A>(_ key: String, defaults: Keymap<A>) -> Keymap<A> where A: RawRepresentable<String> & CaseIterable {
        Keymap.restoring(KeymapCoding.decode(UserDefaults.standard.data(forKey: key)), over: defaults)
    }

    private static func save<A>(_ keymap: Keymap<A>, defaults: Keymap<A>, key: String) where A: RawRepresentable<String> & CaseIterable {
        let overrides = keymap.overrides(relativeTo: defaults)
        if overrides.isEmpty {
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            UserDefaults.standard.set(KeymapCoding.encode(overrides), forKey: key)
        }
        NotificationCenter.default.post(name: didChange, object: nil)
    }
}

/// The last color and width, remembered across Editor windows and launches.
@MainActor
enum EditorPreferences {
    private static let colorKey = "editor.color"
    private static let widthKey = "editor.width"

    static var color: AnnotationColor {
        get { UserDefaults.standard.string(forKey: colorKey).flatMap(AnnotationColor.init(rawValue:)) ?? .red }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: colorKey) }
    }

    static var width: StrokeWidth {
        get {
            guard UserDefaults.standard.object(forKey: widthKey) != nil else { return .medium }
            return StrokeWidth(rawValue: UserDefaults.standard.integer(forKey: widthKey)) ?? .medium
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: widthKey) }
    }
}

extension AnnotationColor {
    var nsColor: NSColor { NSColor(cgColor: cgColor()) ?? .red }
}
