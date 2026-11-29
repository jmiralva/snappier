import AppKit
import SnappierCore

/// Development-only remote control, for driving the installed app in
/// automated checks without a person at the keyboard. Off unless turned on with
/// `defaults write dev.snappier.app debugBridge -bool true`, and then only
/// reachable from the same user session.
///
/// Send commands as distributed notifications named `dev.snappier.debug`
/// with a `command` string and string arguments in `userInfo` (see
/// `scripts/snapctl.swift`). Events are synthesized inside Snappier, so they go
/// through the same AppKit handlers as real input.
@MainActor
final class DebugBridge {
    static let notificationName = Notification.Name("dev.snappier.debug")
    static let defaultsKey = "debugBridge"

    private let handlers: [String: @MainActor ([String: String]) -> Void]
    private var observer: NSObjectProtocol?

    init(handlers: [String: @MainActor ([String: String]) -> Void]) {
        self.handlers = handlers
    }

    func startIfEnabled() {
        guard UserDefaults.standard.bool(forKey: Self.defaultsKey) else { return }
        Log.app.info("Debug bridge on")
        observer = DistributedNotificationCenter.default().addObserver(
            forName: Self.notificationName,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let info = (note.userInfo as? [String: String]) ?? [:]
            MainActor.assumeIsolated { self?.handle(info) }
        }
    }

    private func handle(_ info: [String: String]) {
        let command = info["command"] ?? ""
        Log.app.info("Debug command \(command, privacy: .public) \(info.description, privacy: .public)")
        if let handler = handlers[command] {
            handler(info)
            return
        }
        switch command {
        case "click": click(info)
        case "drag": drag(info)
        case "move": move(info)
        case "key": key(info)
        case "type": type(info)
        case "windows": logWindows()
        case "snapshot": snapshot(info)
        default: Log.app.error("Unknown debug command \(command, privacy: .public)")
        }
    }

    // MARK: Synthesized input, aimed at the key window (or the frontmost Snappier window)

    private var targetWindow: NSWindow? {
        NSApp.keyWindow ?? NSApp.windows.first { $0.isVisible && $0.level.rawValue >= 0 && $0.contentView != nil && !($0 is NSPanel) }
    }

    /// Window-relative point, given with a top-left origin in points.
    private func point(_ x: String?, _ y: String?, in window: NSWindow) -> NSPoint {
        let px = Double(x ?? "") ?? 0
        let py = Double(y ?? "") ?? 0
        return NSPoint(x: px, y: window.frame.height - py)
    }

    private func mouse(_ type: NSEvent.EventType, at location: NSPoint, in window: NSWindow, clickCount: Int = 1, modifiers: NSEvent.ModifierFlags = []) {
        guard let event = NSEvent.mouseEvent(
            with: type,
            location: location,
            modifierFlags: modifiers,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: clickCount,
            pressure: type == .leftMouseUp ? 0 : 1
        ) else { return }
        window.sendEvent(event)
    }

    private func click(_ info: [String: String]) {
        guard let window = targetWindow else { return Log.app.error("No window to click") }
        let p = point(info["x"], info["y"], in: window)
        let count = Int(info["count"] ?? "1") ?? 1
        if let content = window.contentView {
            let hit = content.hitTest(content.convert(p, from: nil))
            Log.app.info("Click hits \(hit.map { String(describing: Swift.type(of: $0)) } ?? "nothing", privacy: .public)")
        }
        for n in 1...max(count, 1) {
            mouse(.leftMouseDown, at: p, in: window, clickCount: n)
            mouse(.leftMouseUp, at: p, in: window, clickCount: n)
        }
    }

    private func move(_ info: [String: String]) {
        guard let window = targetWindow else { return Log.app.error("No window to move in") }
        mouse(.mouseMoved, at: point(info["x"], info["y"], in: window), in: window)
    }

    private func drag(_ info: [String: String]) {
        guard let window = targetWindow else { return Log.app.error("No window to drag in") }
        let start = point(info["x1"], info["y1"], in: window)
        let end = point(info["x2"], info["y2"], in: window)
        let steps = Int(info["steps"] ?? "12") ?? 12
        let mods = (info["mods"] ?? "").split(separator: ",")
        let flags: NSEvent.ModifierFlags = mods.contains("shift") ? .shift : []
        mouse(.leftMouseDown, at: start, in: window, modifiers: flags)
        for i in 1...max(steps, 1) {
            let t = CGFloat(i) / CGFloat(max(steps, 1))
            var p = NSPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t)
            // An optional bow makes freehand strokes curve.
            if let bow = Double(info["bow"] ?? "") { p.y += CGFloat(bow) * sin(.pi * t) }
            mouse(.leftMouseDragged, at: p, in: window, modifiers: flags)
        }
        mouse(.leftMouseUp, at: end, in: window, modifiers: flags)
    }

    /// `chars` plus optional `keyCode` and `mods` (any of "cmd,shift,opt,ctrl").
    /// Routed through NSApp so key equivalents work like real typing.
    private func key(_ info: [String: String]) {
        guard let window = targetWindow else { return Log.app.error("No window for key") }
        let chars = info["chars"] ?? ""
        let keyCode = UInt16(info["keyCode"] ?? "") ?? 0
        var flags: NSEvent.ModifierFlags = []
        let mods = (info["mods"] ?? "").split(separator: ",")
        if mods.contains("cmd") { flags.insert(.command) }
        if mods.contains("shift") { flags.insert(.shift) }
        if mods.contains("opt") { flags.insert(.option) }
        if mods.contains("ctrl") { flags.insert(.control) }
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard let event = NSEvent.keyEvent(
                with: type,
                location: .zero,
                modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber,
                context: nil,
                characters: chars,
                charactersIgnoringModifiers: chars,
                isARepeat: false,
                keyCode: keyCode
            ) else { continue }
            NSApp.sendEvent(event)
        }
    }

    /// A keyDown event from `chars`, `keyCode`, and `mods`, for handlers that
    /// take an event directly.
    static func keyEvent(_ info: [String: String], window: NSWindow?) -> NSEvent? {
        let chars = info["chars"] ?? ""
        var flags: NSEvent.ModifierFlags = []
        let mods = (info["mods"] ?? "").split(separator: ",")
        if mods.contains("cmd") { flags.insert(.command) }
        if mods.contains("shift") { flags.insert(.shift) }
        if mods.contains("opt") { flags.insert(.option) }
        if mods.contains("ctrl") { flags.insert(.control) }
        return NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window?.windowNumber ?? 0,
            context: nil, characters: chars, charactersIgnoringModifiers: chars,
            isARepeat: false, keyCode: UInt16(info["keyCode"] ?? "") ?? 0
        )
    }

    private func type(_ info: [String: String]) {
        for character in info["text"] ?? "" {
            let s = String(character)
            key(["chars": s == "\n" ? "\r" : s, "keyCode": s == "\n" ? "36" : "0"])
        }
    }

    /// Draws the key window's content into a PNG at `path`, even when the
    /// window is covered or on another Space.
    private func snapshot(_ info: [String: String]) {
        guard let path = info["path"], let view = targetWindow?.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            return Log.app.error("Nothing to snapshot")
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        do {
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            Log.app.info("Snapshot written to \(path, privacy: .public)")
        } catch {
            Log.app.error("Snapshot failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func logWindows() {
        for window in NSApp.windows where window.isVisible {
            Log.app.info("Window \(window.windowNumber, privacy: .public) \(String(describing: Swift.type(of: window)), privacy: .public) key=\(window.isKeyWindow, privacy: .public) frame=\(NSStringFromRect(window.frame), privacy: .public) active=\(NSApp.isActive, privacy: .public)")
        }
    }
}
