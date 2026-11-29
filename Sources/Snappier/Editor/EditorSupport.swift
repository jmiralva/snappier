import AppKit
import SnappierCore

/// The Editor's tools, in toolbar order.
enum EditorTool: CaseIterable {
    case select, rectangle, arrow, pen, text, highlighter, marker, blur, crop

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

/// The shortcut store for in-app keys. M9 makes these user-editable; until
/// then it serves the defaults. Everything reads keys from here.
@MainActor
enum KeymapStore {
    static var editor = Keymap<EditorAction>.editorDefaults
    static var history = Keymap<HistoryAction>.historyDefaults
    static var overlay = Keymap<OverlayAction>.overlayDefaults

    /// "Rectangle (R)", or just the title when the action has no key.
    static func tooltip(_ title: String, for action: EditorAction) -> String {
        guard let combo = editor.combo(for: action) else { return title }
        return "\(title) (\(combo.displayString))"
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
