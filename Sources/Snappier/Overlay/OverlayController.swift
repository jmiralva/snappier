import AppKit
import SnappierCore

/// Shows the frozen Overlay on every display and waits for the user to pick
/// something or cancel.
///
/// The Overlay must never trap the user, so besides `Esc` and a right-click
/// it also cancels when Snappier loses activation or another app comes
/// forward, when the Overlay can't take keys within 300 ms, and when the
/// displays change.
@MainActor
final class OverlayController: OverlayViewDelegate {
    private static let activationTimeout: Duration = .milliseconds(300)

    /// The app that was frontmost when the Overlay opened, activated again
    /// when it closes. `nil` when that was Snappier itself.
    private(set) var previousApp: NSRunningApplication?

    private let displays: [FrozenDisplay]
    private let mode: OverlayMode
    /// Window mode: the windows offered for hover, front to back. Empty in Area mode.
    private let hoverableWindows: [WindowInfo]
    /// Window mode: the frontmost window under the cursor, if any.
    private var hoveredWindow: WindowInfo?
    private var windows: [OverlayWindow] = []
    private var observers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var activationTimeoutTask: Task<Void, Never>?
    private var continuation: CheckedContinuation<OverlayOutcome, Never>?
    private var hasStarted = false
    private var hasFinished = false

    /// Screenshot or Recording, switched with `S` and `V`. Read it after `run()`.
    private(set) var captureKind: CaptureKind
    /// Whether a Recording takes the mic, toggled with `M`.
    private(set) var micOn: Bool
    /// False for Window and Text capture, which only take Screenshots.
    private let canRecord: Bool

    /// `captureKind` nil: Screenshots only, with no mode pill.
    init(displays: [FrozenDisplay], mode: OverlayMode, captureKind: CaptureKind? = nil, micOn: Bool = false) {
        self.displays = displays
        self.mode = mode
        self.captureKind = captureKind ?? .screenshot
        self.micOn = micOn
        canRecord = captureKind != nil
        if case .window(let windows) = mode {
            hoverableWindows = windows
        } else {
            hoverableWindows = []
        }
    }

    /// Shows the Overlay and returns once it has closed. Resolves exactly once;
    /// calling it again returns `.cancelled` right away.
    func run() async -> OverlayOutcome {
        guard !hasStarted else { return .cancelled }
        hasStarted = true
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            show()
        }
    }

    // MARK: - Showing

    private func show() {
        guard !displays.isEmpty else {
            finish(.cancelled)
            return
        }

        previousApp = NSRunningApplication.frontmostOtherThanSnappier()

        windows = displays.map { OverlayWindow(frozen: $0, mode: mode, delegate: self) }
        updatePills()
        for window in windows {
            window.orderFrontRegardless()
        }
        NSApp.activate()

        let keyIndex = ScreenGeometry.screenIndex(
            containing: NSEvent.mouseLocation,
            frames: windows.map(\.frame)
        ) ?? 0
        let keyWindow = windows[keyIndex]
        keyWindow.makeKeyAndOrderFront(nil)
        keyWindow.overlayView.cursor.set()
        // Show the magnifier, or light up the window, under the cursor
        // without waiting for it to move.
        for window in windows {
            window.overlayView.updateMagnifierFromMouseLocation()
        }
        updateHoveredWindow()

        observe(NSApplication.didResignActiveNotification) { controller in
            // The user switched away (⌘⇥, a notification click): leave
            // activation with whatever they switched to.
            controller.finish(.cancelled, reactivatingPreviousApp: false)
        }
        // Snappier may not have been activated (the Overlay is a non-activating
        // panel), so also watch for any other app coming forward.
        let workspaceToken = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let self, !self.hasFinished, app != NSRunningApplication.current else { return }
                self.finish(.cancelled, reactivatingPreviousApp: false)
            }
        }
        workspaceObservers.append(workspaceToken)
        observe(NSApplication.didChangeScreenParametersNotification) { controller in
            Log.capture.info("Displays changed while the Overlay was up; cancelling")
            controller.finish(.cancelled)
        }
        activationTimeoutTask = Task { [weak self] in
            try? await Task.sleep(for: Self.activationTimeout)
            guard !Task.isCancelled, let self, !self.hasFinished,
                  !self.windows.contains(where: \.isKeyWindow) else { return }
            Log.capture.error("Overlay could not take keys")
            self.finish(.cancelled)
        }
    }

    private func observe(_ name: Notification.Name, _ handler: @escaping @MainActor (OverlayController) -> Void) {
        let token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.hasFinished else { return }
                handler(self)
            }
        }
        observers.append(token)
    }

    // MARK: - Window mode

    /// Finds the window under the cursor and tells every display's view, so
    /// each one highlights its part of it.
    private func updateHoveredWindow() {
        guard case .window = mode else { return }
        let hovered = WindowList.topmost(at: NSEvent.mouseLocation, in: hoverableWindows)
        guard hovered != hoveredWindow else { return }
        hoveredWindow = hovered
        for window in windows {
            window.overlayView.hoveredWindowFrame = hovered?.frame
        }
    }

    // MARK: - Finishing

    /// The single exit: tears everything down and resumes `run()`. Later calls are ignored.
    private func finish(_ outcome: OverlayOutcome, reactivatingPreviousApp: Bool = true) {
        guard !hasFinished, let continuation else { return }
        hasFinished = true
        self.continuation = nil

        tearDown()
        if reactivatingPreviousApp {
            // Hand activation back so `⌘V` pastes into the app the user was in.
            previousApp?.reactivate()
        }
        continuation.resume(returning: outcome)
    }

    private func tearDown() {
        activationTimeoutTask?.cancel()
        activationTimeoutTask = nil
        for token in observers {
            NotificationCenter.default.removeObserver(token)
        }
        observers = []
        for token in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
        }
        workspaceObservers = []
        for window in windows {
            window.orderOut(nil)
            window.close()
        }
        windows = []
    }

    private func updatePills() {
        let keys = KeymapStore.overlay
        let content = canRecord ? OverlayPillLayer.Content(
            isRecording: captureKind == .recording,
            micOn: micOn,
            screenshotKey: keys.combo(for: .screenshotMode)?.displayString,
            recordingKey: keys.combo(for: .recordingMode)?.displayString,
            micKey: keys.combo(for: .toggleMic)?.displayString
        ) : nil
        for window in windows {
            window.overlayView.pill = content
        }
    }

    // MARK: - OverlayViewDelegate

    func overlayView(_ view: OverlayView, perform action: OverlayAction) {
        guard canRecord else { return }
        switch action {
        case .screenshotMode: captureKind = .screenshot
        case .recordingMode: captureKind = .recording
        case .toggleMic:
            // From Screenshot mode, M means "record with the mic".
            if captureKind == .recording {
                micOn.toggle()
            } else {
                captureKind = .recording
                micOn = true
            }
        case .wholeDisplay: return
        }
        updatePills()
    }

    func overlayView(_ view: OverlayView, didSelect localRect: CGRect) {
        finish(.selection(displayID: view.frozen.displayID, localRect: localRect))
    }

    func overlayViewDidRequestWholeDisplay(_ view: OverlayView) {
        let frozenIDs = Set(displays.map(\.displayID))
        let displayID: CGDirectDisplayID
        if let underCursor = DisplayLocator.displayUnderCursor(), frozenIDs.contains(underCursor) {
            displayID = underCursor
        } else if let keyWindow = windows.first(where: \.isKeyWindow) {
            displayID = keyWindow.displayID
        } else {
            displayID = view.frozen.displayID
        }
        finish(.wholeDisplay(displayID))
    }

    func overlayViewDidCancel(_ view: OverlayView) {
        finish(.cancelled)
    }

    /// Tracking areas are `.activeAlways`, so the other displays' views would
    /// still react to the cursor entering them mid-drag. Only the view where
    /// the drag began shows the magnifier until it ends.
    func overlayViewDidBeginDrag(_ view: OverlayView) {
        for window in windows where window.overlayView !== view {
            window.overlayView.isMagnifierSuppressed = true
        }
    }

    func overlayViewDidEndDrag(_ view: OverlayView) {
        for window in windows {
            window.overlayView.isMagnifierSuppressed = false
        }
    }

    func overlayViewDidMoveCursor(_ view: OverlayView) {
        updateHoveredWindow()
    }

    /// Captures the window under the cursor at mouse-up. Where there's no
    /// window, nothing happens and the Overlay stays open.
    func overlayViewDidClick(_ view: OverlayView) {
        updateHoveredWindow()
        guard let hoveredWindow else { return }
        finish(.window(hoveredWindow))
    }
}
