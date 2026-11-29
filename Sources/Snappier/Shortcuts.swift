@preconcurrency import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    static let captureArea = Self("captureArea", default: .init(.three, modifiers: [.option, .shift]))
    static let captureWindow = Self("captureWindow", default: .init(.four, modifiers: [.option, .shift]))
    static let captureText = Self("captureText", default: .init(.two, modifiers: [.option, .shift]))
    static let recordArea = Self("recordArea", default: .init(.five, modifiers: [.option, .shift]))
    static let captureAreaLastMode = Self("captureAreaLastMode", default: .init(.six, modifiers: [.command, .shift]))
    /// Registered only while recording.
    static let stopRecording = Self("stopRecording", default: .init(.period, modifiers: [.command]))
}

/// Registers Snappier's global hotkeys. The rest of the app only talks to this type.
@MainActor
enum Shortcuts {
    static func install(
        onCaptureArea: @escaping @MainActor () -> Void,
        onCaptureWindow: @escaping @MainActor () -> Void,
        onCaptureText: @escaping @MainActor () -> Void,
        onRecordArea: @escaping @MainActor () -> Void,
        onCaptureAreaLastMode: @escaping @MainActor () -> Void,
        onStopRecording: @escaping @MainActor () -> Void
    ) {
        KeyboardShortcuts.onKeyDown(for: .captureArea) { onCaptureArea() }
        KeyboardShortcuts.onKeyDown(for: .captureWindow) { onCaptureWindow() }
        KeyboardShortcuts.onKeyDown(for: .captureText) { onCaptureText() }
        KeyboardShortcuts.onKeyDown(for: .recordArea) { onRecordArea() }
        KeyboardShortcuts.onKeyDown(for: .captureAreaLastMode) { onCaptureAreaLastMode() }
        KeyboardShortcuts.onKeyDown(for: .stopRecording) { onStopRecording() }
        KeyboardShortcuts.disable(.stopRecording)
    }

    /// `⌘.` only belongs to Snappier while a Recording runs.
    static func setStopRecordingEnabled(_ enabled: Bool) {
        if enabled {
            KeyboardShortcuts.enable(.stopRecording)
        } else {
            KeyboardShortcuts.disable(.stopRecording)
        }
    }
}
