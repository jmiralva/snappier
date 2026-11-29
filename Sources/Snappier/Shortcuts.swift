import AppKit
import Carbon.HIToolbox
@preconcurrency import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    static let captureArea = Self("captureArea", default: .init(.three, modifiers: [.option, .shift]))
    static let captureWindow = Self("captureWindow", default: .init(.four, modifiers: [.option, .shift]))
    static let captureText = Self("captureText", default: .init(.two, modifiers: [.option, .shift]))
    static let recordArea = Self("recordArea", default: .init(.five, modifiers: [.option, .shift]))
    static let captureAreaLastMode = Self("captureAreaLastMode", default: .init(.six, modifiers: [.command, .shift]))
    static let captureFullScreen = Self("captureFullScreen")
    static let openHistory = Self("openHistory")
    /// Registered only while recording.
    static let stopRecording = Self("stopRecording", default: .init(.period, modifiers: [.command]))
}

/// A system-wide shortcut, listed in Settings.
struct GlobalShortcut: Identifiable {
    let name: KeyboardShortcuts.Name
    let title: String
    var id: String { name.rawValue }

    /// The Global group, in the spec's order.
    static let global: [GlobalShortcut] = [
        .init(name: .captureArea, title: "Capture area"),
        .init(name: .captureWindow, title: "Capture window"),
        .init(name: .captureAreaLastMode, title: "Capture area (last-used mode)"),
        .init(name: .recordArea, title: "Record area"),
        .init(name: .captureText, title: "Text capture"),
        .init(name: .captureFullScreen, title: "Capture full screen"),
        .init(name: .openHistory, title: "Open History"),
    ]

    /// The Recording group.
    static let recording: [GlobalShortcut] = [
        .init(name: .stopRecording, title: "Stop recording"),
    ]
}

/// Registers Snappier's global hotkeys. The rest of the app only talks to this type.
@MainActor
enum Shortcuts {
    private static var isRecording = false

    static func install(
        onCaptureArea: @escaping @MainActor () -> Void,
        onCaptureWindow: @escaping @MainActor () -> Void,
        onCaptureText: @escaping @MainActor () -> Void,
        onRecordArea: @escaping @MainActor () -> Void,
        onCaptureAreaLastMode: @escaping @MainActor () -> Void,
        onCaptureFullScreen: @escaping @MainActor () -> Void,
        onOpenHistory: @escaping @MainActor () -> Void,
        onStopRecording: @escaping @MainActor () -> Void
    ) {
        KeyboardShortcuts.onKeyDown(for: .captureArea) { onCaptureArea() }
        KeyboardShortcuts.onKeyDown(for: .captureWindow) { onCaptureWindow() }
        KeyboardShortcuts.onKeyDown(for: .captureText) { onCaptureText() }
        KeyboardShortcuts.onKeyDown(for: .recordArea) { onRecordArea() }
        KeyboardShortcuts.onKeyDown(for: .captureAreaLastMode) { onCaptureAreaLastMode() }
        KeyboardShortcuts.onKeyDown(for: .captureFullScreen) { onCaptureFullScreen() }
        KeyboardShortcuts.onKeyDown(for: .openHistory) { onOpenHistory() }
        KeyboardShortcuts.onKeyDown(for: .stopRecording) { onStopRecording() }
        KeyboardShortcuts.disable(.stopRecording)
    }

    /// The stop key only belongs to Snappier while a Recording runs.
    static func setStopRecordingEnabled(_ enabled: Bool) {
        isRecording = enabled
        if enabled {
            KeyboardShortcuts.enable(.stopRecording)
        } else {
            KeyboardShortcuts.disable(.stopRecording)
        }
    }

    static func shortcut(for name: KeyboardShortcuts.Name) -> KeyboardShortcuts.Shortcut? {
        KeyboardShortcuts.getShortcut(for: name)
    }

    /// Saves a new shortcut (nil clears it) and registers it.
    static func set(_ shortcut: KeyboardShortcuts.Shortcut?, for name: KeyboardShortcuts.Name) {
        if name == .stopRecording { KeyboardShortcuts.disable(.stopRecording) }
        KeyboardShortcuts.setShortcut(shortcut, for: name)
        // Setting re-registers the key; the stop key must stay off until a Recording starts.
        if name == .stopRecording, !isRecording { KeyboardShortcuts.disable(.stopRecording) }
        NotificationCenter.default.post(name: KeymapStore.didChange, object: nil)
    }

    static func reset(_ name: KeyboardShortcuts.Name) {
        set(name.defaultShortcut, for: name)
    }

    /// Turns every global shortcut off while one is being recorded, so
    /// pressing an existing one types it instead of starting a capture.
    static func setPaused(_ paused: Bool) {
        KeyboardShortcuts.isEnabled = !paused
    }

    /// "⌥⇧3" for menus and tooltips, or nil when not set.
    static func displayString(for name: KeyboardShortcuts.Name) -> String? {
        shortcut(for: name).map(\.displayString)
    }

    /// True when macOS (System Settings › Keyboard Shortcuts) or another
    /// app already uses `shortcut` system-wide. Call while paused, so
    /// Snappier's own registrations don't count.
    static func isTakenElsewhere(_ shortcut: KeyboardShortcuts.Shortcut) -> Bool {
        let system = systemShortcuts()
        if system.contains(where: { $0.carbonKeyCode == shortcut.carbonKeyCode && $0.carbonModifiers == shortcut.carbonModifiers }) {
            return true
        }
        // Another app holds it if an exclusive registration is refused.
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(shortcut.carbonKeyCode),
            UInt32(shortcut.carbonModifiers),
            EventHotKeyID(signature: 0x534E_5050, id: 0xFFFF),
            GetEventDispatcherTarget(),
            OptionBits(kEventHotKeyExclusive),
            &ref
        )
        if let ref { UnregisterEventHotKey(ref) }
        return status == OSStatus(eventHotKeyExistsErr)
    }

    private static func systemShortcuts() -> [KeyboardShortcuts.Shortcut] {
        var unmanaged: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&unmanaged) == noErr,
              let entries = unmanaged?.takeRetainedValue() as? [[String: Any]] else { return [] }
        return entries.compactMap { entry in
            guard (entry[kHISymbolicHotKeyEnabled] as? Bool) == true,
                  let code = entry[kHISymbolicHotKeyCode] as? Int,
                  let modifiers = entry[kHISymbolicHotKeyModifiers] as? Int else { return nil }
            return KeyboardShortcuts.Shortcut(carbonKeyCode: code, carbonModifiers: modifiers)
        }
    }
}

extension KeyboardShortcuts.Shortcut {
    /// Spelled like in-app keys: `⌥⇧3`, `⌘.`, `⌃Space`.
    var displayString: String {
        let named: String? = switch carbonKeyCode {
        case kVK_Space: "Space"
        case kVK_Return, kVK_ANSI_KeypadEnter: "Return"
        case kVK_Delete: "Delete"
        case kVK_ForwardDelete: "⌦"
        case kVK_Tab: "Tab"
        default: nil
        }
        guard let named else { return description }
        return modifiers.description + named
    }
}
