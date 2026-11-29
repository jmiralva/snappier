@preconcurrency import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    static let captureArea = Self("captureArea", default: .init(.three, modifiers: [.option, .shift]))
    static let captureWindow = Self("captureWindow", default: .init(.four, modifiers: [.option, .shift]))
    static let captureText = Self("captureText", default: .init(.two, modifiers: [.option, .shift]))
}

/// Registers Snappier's global hotkeys. The rest of the app only talks to this type.
@MainActor
enum Shortcuts {
    static func install(
        onCaptureArea: @escaping @MainActor () -> Void,
        onCaptureWindow: @escaping @MainActor () -> Void,
        onCaptureText: @escaping @MainActor () -> Void
    ) {
        KeyboardShortcuts.onKeyDown(for: .captureArea) { onCaptureArea() }
        KeyboardShortcuts.onKeyDown(for: .captureWindow) { onCaptureWindow() }
        KeyboardShortcuts.onKeyDown(for: .captureText) { onCaptureText() }
    }
}
