import AppKit
import ImageIO
import SnappierCore

/// Runs a screenshot from start to finish: permission, capture, shutter sound,
/// save to the Library, copy to the clipboard, and the confirmation toast.
/// Every capture mode goes through `run`, so only one capture is in progress
/// at a time, alerts included.
@MainActor
final class CaptureCoordinator {
    enum SaveError: LocalizedError {
        case encodingFailed

        var errorDescription: String? {
            switch self {
            case .encodingFailed:
                "The screenshot could not be encoded as a PNG image."
            }
        }
    }

    enum StageError: LocalizedError {
        case noDisplays
        case cropFailed
        case frozenSizeMismatch

        var errorDescription: String? {
            switch self {
            case .noDisplays:
                "No display could be captured."
            case .cropFailed:
                "The Selection could not be cut from the screenshot."
            case .frozenSizeMismatch:
                "The screenshot doesn't match the display's current size."
            }
        }
    }

    /// Replaced when the Library folder changes in Settings.
    var library: Library
    private let capturer: ScreenCapturer
    private let statusItem: NSStatusItem

    /// True from the moment a capture starts until its last alert or toast is shown.
    private(set) var isCapturing = false

    private enum RecordingState {
        case idle
        case countingDown(RecordingIndicator)
        /// The stream is starting, which waits on any permission prompt.
        case starting(RecordingIndicator)
        case recording(RecordingSession, RecordingIndicator, startedAt: Date, cap: Task<Void, Never>)
        case stopping
    }

    private var recordingState = RecordingState.idle

    /// A stop arrived while the stream was starting; honored once it starts.
    private var stopRequestedWhileStarting = false

    /// A Recording is counting down, running, or being saved.
    var isRecordingActive: Bool {
        if case .idle = recordingState { false } else { true }
    }

    /// Called with true when a Recording starts and false once it has stopped,
    /// so the menu bar icon and the stop shortcut can follow.
    var onRecordingChange: (@MainActor (Bool) -> Void)?

    init(library: Library, capturer: ScreenCapturer, statusItem: NSStatusItem) {
        self.library = library
        self.capturer = capturer
        self.statusItem = statusItem
    }

    /// Captures the whole display under the cursor.
    func captureFullScreen() async {
        let taken = await run {
            let displayID: CGDirectDisplayID
            if let underCursor = DisplayLocator.displayUnderCursor() {
                displayID = underCursor
            } else {
                displayID = CGMainDisplayID()
                Log.capture.info("No screens found; using the main display \(displayID, privacy: .public)")
            }
            Log.capture.info("Capturing display \(displayID, privacy: .public)")
            return try await capturer.captureDisplay(displayID)
        }
        if taken { Analytics.track(.capture(.screenshot, .fullScreen)) }
    }

    /// Freezes every display under the Overlay and captures the Selection,
    /// or the whole display on `Space`.
    /// `kind` is the mode the Overlay opens in; `S` and `V` switch it there.
    /// A Recording starts after the Overlay closes.
    func captureArea(startingAs kind: CaptureKind = .screenshot) async {
        guard !isRecordingActive || kind == .screenshot else { return await stopRecording() }
        var target: RecordTarget?
        var mode = UsageEvent.CaptureMode.area
        let taken = await run {
            switch try await selectArea(logName: "Area", startingAs: kind) {
            case .image(let captured, let wholeDisplay):
                if wholeDisplay { mode = .fullScreen }
                return captured
            case .record(let recordTarget): target = recordTarget; return nil
            case nil: return nil
            }
        }
        if taken { Analytics.track(.capture(.screenshot, mode)) }
        if let target { await record(target) }
    }

    /// The Record area shortcut: starts a Recording, or stops the one running.
    func toggleRecording() async {
        if isRecordingActive {
            await stopRecording()
        } else {
            await captureArea(startingAs: .recording)
        }
    }

    /// `⌘⇧6`: Area in whichever mode was used last.
    func captureAreaInLastMode() async {
        await captureArea(startingAs: Self.lastKind)
    }

    enum AreaResult {
        /// `wholeDisplay`: `Space` took the whole display.
        case image(CapturedImage, wholeDisplay: Bool)
        case record(RecordTarget)
    }

    struct RecordTarget {
        let displayID: CGDirectDisplayID
        /// The display's frame in AppKit global points.
        let displayFrame: CGRect
        let scale: CGFloat
        /// Display-local points, bottom-left origin; nil for the whole display.
        let localRect: CGRect?
        let microphone: Bool
    }

    private static let lastKindKey = "overlay.lastKind"
    private static let micKey = "overlay.micOn"

    private static var lastKind: CaptureKind {
        UserDefaults.standard.string(forKey: lastKindKey) == "recording" ? .recording : .screenshot
    }

    /// The Overlay in Area mode: the Selection, or the whole display on
    /// `Space`, as a Screenshot or a Recording target; nil when cancelled.
    /// `startingAs` nil offers Screenshots only (Text capture).
    private func selectArea(logName: String, startingAs kind: CaptureKind? = nil) async throws -> AreaResult? {
        let displays = try await freezeDisplays()
        let defaults = UserDefaults.standard
        let controller = OverlayController(displays: displays, mode: .area, captureKind: kind, micOn: defaults.bool(forKey: Self.micKey))
        let outcome = await controller.run()
        if kind != nil, outcome != .cancelled {
            defaults.set(controller.captureKind == .recording ? "recording" : "screenshot", forKey: Self.lastKindKey)
            defaults.set(controller.micOn, forKey: Self.micKey)
        }
        if controller.captureKind == .recording {
            let target: (CGDirectDisplayID, CGRect?)
            switch outcome {
            case .selection(let displayID, let localRect): target = (displayID, localRect)
            case .wholeDisplay(let displayID): target = (displayID, nil)
            case .window, .cancelled:
                Log.capture.info("Recording cancelled in the Overlay")
                return nil
            }
            guard let frozen = displays.first(where: { $0.displayID == target.0 }) else { return nil }
            return .record(RecordTarget(displayID: frozen.displayID, displayFrame: frozen.frame, scale: frozen.captured.scale, localRect: target.1, microphone: controller.micOn))
        }
        switch outcome {
        case .selection(let displayID, let localRect):
            guard let frozen = displays.first(where: { $0.displayID == displayID }) else { return nil }
            let pixels = SelectionGeometry.pixelRect(
                forLocal: localRect,
                displayHeight: frozen.frame.height,
                scale: frozen.captured.scale
            )
            Log.capture.info("Capturing a Selection of \(Int(pixels.width), privacy: .public)x\(Int(pixels.height), privacy: .public) px on display \(displayID, privacy: .public)")
            guard let cropped = frozen.captured.cropped(toPixels: pixels) else { throw StageError.cropFailed }
            return .image(cropped, wholeDisplay: false)
        case .wholeDisplay(let displayID):
            Log.capture.info("Capturing the whole display \(displayID, privacy: .public)")
            return displays.first { $0.displayID == displayID }.map { .image($0.captured, wholeDisplay: true) }
        case .window, .cancelled:
            Log.capture.info("\(logName, privacy: .public) capture cancelled")
            return nil
        }
    }

    /// Freezes every display under the Overlay, highlights the window under
    /// the cursor, and captures the clicked window live.
    func captureWindow() async {
        let taken = await run {
            // Only windows ScreenCaptureKit can capture are offered for hover.
            // The fetch runs while the displays freeze.
            let capturer = self.capturer
            async let shareableIDs = capturer.shareableWindowIDs()
            let entries = CGWindowListCopyWindowInfo(
                [.optionOnScreenOnly, .excludeDesktopElements],
                kCGNullWindowID
            ) as? [[String: Any]] ?? []
            let parsed = WindowList.parse(
                entries,
                primaryHeight: NSScreen.screens.first?.frame.height ?? 0,
                excludingPID: getpid()
            )
            let displays = try await freezeDisplays()
            let shareable = try await shareableIDs
            let windows = parsed.filter { shareable.contains($0.id) }
            Log.capture.info("Window list: \(windows.count, privacy: .public) capturable windows")

            let controller = OverlayController(displays: displays, mode: .window(windows))
            let outcome = await controller.run()
            switch outcome {
            case .window(let info):
                // The previous app normally stayed active under the Overlay;
                // if the Overlay had to hand activation back, capturing that
                // app's own window before it is active again would show it
                // inactive, with grey traffic lights.
                if let previousApp = controller.previousApp, previousApp.processIdentifier == info.ownerPID {
                    await ActivationWait().run(for: previousApp, timeout: .milliseconds(500))
                }
                Log.capture.info("Capturing window \(info.id, privacy: .public)")
                return try await capturer.captureWindow(info.id)
            case .selection, .wholeDisplay, .cancelled:
                Log.capture.info("Window capture cancelled")
                return nil
            }
        }
        if taken { Analytics.track(.capture(.screenshot, .window)) }
    }

    /// Captures every display as it looks now, for the Overlay to show.
    private func freezeDisplays() async throws -> [FrozenDisplay] {
        let started = ContinuousClock.now
        let screens: [(id: CGDirectDisplayID, frame: CGRect)] = NSScreen.screens.compactMap { screen in
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            return number.map { (CGDirectDisplayID($0.uint32Value), screen.frame) }
        }
        var displays = try await captureScreens(screens)
        // A cached display can carry stale dimensions after a resolution
        // change; the crop would then cut the wrong pixels.
        if !Self.sizeMismatches(in: displays).isEmpty {
            Log.capture.info("Refetching display content and freezing again")
            await capturer.invalidateContent()
            displays = try await captureScreens(screens)
            guard Self.sizeMismatches(in: displays).isEmpty else { throw StageError.frozenSizeMismatch }
        }
        let frozenMilliseconds = Int((ContinuousClock.now - started) / .milliseconds(1))
        Log.capture.info("Overlay frozen in \(frozenMilliseconds, privacy: .public) ms")
        return displays
    }

    /// Captures `screens`, leaving out any display that has no image.
    private func captureScreens(_ screens: [(id: CGDirectDisplayID, frame: CGRect)]) async throws -> [FrozenDisplay] {
        let images = try await capturer.captureDisplays(screens.map(\.id))
        let displays = screens.compactMap { screen in
            images[screen.id].map { FrozenDisplay(displayID: screen.id, frame: screen.frame, captured: $0) }
        }
        if displays.count < screens.count {
            Log.capture.error("\(screens.count - displays.count, privacy: .public) display(s) had no image; leaving them out of the Overlay")
        }
        guard !displays.isEmpty else { throw StageError.noDisplays }
        return displays
    }

    /// The displays whose image isn't `frame.size × scale` pixels, ±1 px for
    /// rounding. Logs each one.
    private static func sizeMismatches(in displays: [FrozenDisplay]) -> [FrozenDisplay] {
        displays.filter { display in
            let expectedWidth = Int((display.frame.width * display.captured.scale).rounded())
            let expectedHeight = Int((display.frame.height * display.captured.scale).rounded())
            let width = display.captured.image.width
            let height = display.captured.image.height
            guard abs(width - expectedWidth) > 1 || abs(height - expectedHeight) > 1 else { return false }
            Log.capture.error("Frozen image of display \(display.displayID, privacy: .public) is \(width, privacy: .public)x\(height, privacy: .public) px, expected \(expectedWidth, privacy: .public)x\(expectedHeight, privacy: .public) px")
            return true
        }
    }

    /// Text capture: select an area in the Overlay, and its text goes to the
    /// clipboard. Nothing is saved and no Editor opens.
    func captureText() async {
        var mode = UsageEvent.CaptureMode.area
        let taken = await run(stage: {
            guard case .image(let captured, let wholeDisplay) = try await selectArea(logName: "Text") else { return nil }
            if wholeDisplay { mode = .fullScreen }
            return captured
        }, then: { [weak self] captured in
            await self?.copyText(from: captured)
        })
        if taken { Analytics.track(.capture(.text, mode)) }
    }

    private func copyText(from captured: CapturedImage) async {
        let text: String
        do {
            text = try await TextRecognition.text(in: captured.image, scale: captured.scale)
        } catch {
            Log.capture.error("Text recognition failed: \(error.localizedDescription, privacy: .public)")
            text = ""
        }
        guard !text.isEmpty else {
            Log.capture.info("Text capture: no text found")
            NSSound.beep()
            Toast.show("No text found", below: statusItem)
            return
        }
        Log.capture.info("Text capture: copied \(text.count, privacy: .public) characters")
        Toast.show(Clipboard.copyText(text) ? "Text copied" : "Couldn't copy the text", below: statusItem)
    }

    /// The single entry for every capture mode. `stage` returns the captured
    /// image, or `nil` when the user cancelled. Returns true when an image
    /// was captured and handed to `finish`.
    @discardableResult
    private func run(_ stage: @MainActor () async throws -> CapturedImage?) async -> Bool {
        await run(stage: stage, then: { [weak self] captured in await self?.finish(captured) })
    }

    @discardableResult
    private func run(
        stage: @MainActor () async throws -> CapturedImage?,
        then finish: @MainActor (CapturedImage) async -> Void
    ) async -> Bool {
        guard !isCapturing else {
            Log.capture.info("Capture ignored: one is already in progress")
            return false
        }
        isCapturing = true
        defer { isCapturing = false }

        guard PermissionGate.ensureScreenRecording() else { return false }

        let captured: CapturedImage
        do {
            guard let result = try await stage() else { return false }
            captured = result
        } catch {
            Log.capture.error("Capture failed: \(error.localizedDescription, privacy: .public)")
            if CaptureErrors.isPermissionError(error) {
                PermissionGate.showAccessNeededAlert()
            } else {
                showFailureAlert(title: "Couldn't take the screenshot", error: error)
            }
            return false
        }

        await finish(captured)
        return true
    }

    /// Plays the shutter and saves the Original right away, so nothing is
    /// ever lost, then opens the Editor once this capture's guard is released.
    private func finish(_ captured: CapturedImage) async {
        ShutterSound.play()
        var saved: SavedOriginal?
        do {
            let (url, pngData) = try await Self.encodeAndSave(captured, to: library)
            saved = SavedOriginal(url: url, pngData: pngData)
            Log.capture.info("Saved screenshot (\(captured.image.width, privacy: .public)x\(captured.image.height, privacy: .public) px) to \(url.path, privacy: .public)")
        } catch {
            Log.capture.error("Save failed: \(error.localizedDescription, privacy: .public)")
            // Saving failed: the clipboard is the only copy, so fill it now.
            if let pngData = ImageEncoding.png(from: captured.image, scale: captured.scale), Clipboard.copyImage(pngData: pngData) {
                Toast.show("Copied, not saved", below: statusItem)
            }
            showFailureAlert(title: "Couldn't save the screenshot", error: error)
            return
        }
        // The Editor can stay open for a while; a new capture may start meanwhile.
        Task { [weak self] in await self?.edit(captured, saved: saved) }
    }

    private struct SavedOriginal {
        let url: URL
        let pngData: Data
    }

    /// Opens a Screenshot from the Library in the Editor. With a Companion
    /// file, its Original and Annotations come back editable; without one,
    /// the PNG itself is the Original.
    func editExisting(_ url: URL) async {
        do {
            let companion = try CompanionFile.read(for: url)
            let pngData = try companion?.originalPNG ?? Data(contentsOf: url)
            guard let source = CGImageSourceCreateWithData(pngData as CFData, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                throw SaveError.encodingFailed
            }
            let scale = companion.map { CGFloat($0.scale) } ?? Self.scale(of: source)
            let capturedAt = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()
            let captured = CapturedImage(image: image, scale: scale, capturedAt: capturedAt)
            await edit(captured, saved: SavedOriginal(url: url, pngData: pngData), annotations: companion?.annotations ?? [], crop: companion?.crop)
        } catch {
            Log.editor.error("Could not open \(url.path, privacy: .public): \(error.localizedDescription, privacy: .public)")
            showFailureAlert(title: "Couldn't open the screenshot", error: error)
        }
    }

    /// History's `⌘V`: the clipboard image becomes a new Screenshot, saved
    /// to the Library like a Capture, and opens in the Editor.
    func pasteFromClipboard() async {
        guard let data = Clipboard.imageData(),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            Log.history.info("Paste: no image on the clipboard")
            NSSound.beep()
            Toast.show("No image to paste", below: statusItem)
            return
        }
        let captured = CapturedImage(image: image, scale: Self.scale(of: source), capturedAt: Date())
        do {
            let (url, pngData) = try await Self.encodeAndSave(captured, to: library)
            Log.history.info("Pasted a \(image.width, privacy: .public)x\(image.height, privacy: .public) image as \(url.lastPathComponent, privacy: .public)")
            await edit(captured, saved: SavedOriginal(url: url, pngData: pngData))
        } catch {
            Log.history.error("Could not save the pasted image: \(error.localizedDescription, privacy: .public)")
            showFailureAlert(title: "Couldn't save the pasted image", error: error)
        }
    }

    /// A PNG's scale from its DPI: 144 DPI is 2x. Defaults to 1.
    private static func scale(of source: CGImageSource) -> CGFloat {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        guard let dpi = properties?[kCGImagePropertyDPIWidth] as? Double, dpi > 0 else { return 1 }
        return max(1, (dpi / 72).rounded())
    }

    /// Opens the Editor. `⌘C`/`Return` copies the Rendered image, replaces
    /// the saved PNG with it, and writes the Companion file.
    private func edit(_ captured: CapturedImage, saved: SavedOriginal?, annotations: [Annotation] = [], crop: CGRect? = nil) async {
        let editor = EditorController(captured: captured, annotations: annotations, crop: crop)
        editor.showMessage = { [statusItem] message in Toast.show(message, below: statusItem) }
        guard case .finished(let rendered, let annotations, let crop, let text) = await editor.run() else { return }
        let library = library
        do {
            let pngData = try await Self.encodeRendered(rendered, annotations: annotations, crop: crop, original: saved, library: library)
            if let text {
                Toast.show(Clipboard.copyText(text) ? "Text copied" : "Saved, not copied", below: statusItem)
            } else if Clipboard.copyImage(pngData: pngData) {
                Toast.show("Copied", below: statusItem)
            } else {
                Toast.show("Saved, not copied", below: statusItem)
            }
        } catch {
            Log.editor.error("Saving the Rendered image failed: \(error.localizedDescription, privacy: .public)")
            if let pngData = ImageEncoding.png(from: rendered.image, scale: rendered.scale), Clipboard.copyImage(pngData: pngData) {
                Toast.show("Copied, not saved", below: statusItem)
            }
            showFailureAlert(title: "Couldn't save the screenshot", error: error)
        }
    }

    /// Encodes the Rendered image, writes it over the saved Original, and
    /// writes the Companion file with the Original and its Annotations.
    /// With no Annotations and no Crop, the saved Original already is the Rendered image.
    @concurrent
    private nonisolated static func encodeRendered(
        _ rendered: CapturedImage,
        annotations: [Annotation],
        crop: CGRect?,
        original: SavedOriginal?,
        library: Library
    ) async throws -> Data {
        guard let pngData = ImageEncoding.png(from: rendered.image, scale: rendered.scale) else {
            throw SaveError.encodingFailed
        }
        guard let original else {
            _ = try library.saveScreenshot(pngData, capturedAt: rendered.capturedAt)
            return pngData
        }
        if annotations.isEmpty && crop == nil {
            // Re-editing that removed every Annotation: the PNG on disk still
            // shows the old ones, so put the Original back.
            let companionURL = CompanionFile.url(for: original.url)
            if FileManager.default.fileExists(atPath: companionURL.path) {
                try library.replaceRendered(pngData, at: original.url)
                try FileManager.default.removeItem(at: companionURL)
            }
            return pngData
        }
        try CompanionFile(originalPNG: original.pngData, scale: Double(rendered.scale), annotations: annotations, crop: crop)
            .write(for: original.url)
        try library.replaceRendered(pngData, at: original.url)
        Log.editor.info("Saved Rendered image with \(annotations.count, privacy: .public) Annotation(s) to \(original.url.path, privacy: .public)")
        return pngData
    }

    /// Encodes and writes the PNG off the main actor.
    @concurrent
    private nonisolated static func encodeAndSave(_ captured: CapturedImage, to library: Library) async throws -> (URL, Data) {
        guard let pngData = ImageEncoding.png(from: captured.image, scale: captured.scale) else {
            throw SaveError.encodingFailed
        }
        let url = try library.saveScreenshot(pngData, capturedAt: captured.capturedAt)
        return (url, pngData)
    }

    /// Folder problems name the Library folder rather than the hidden file
    /// Snappier was writing, and point to Settings.
    private static func explanation(for error: Error, library: Library) -> String {
        let folder = (library.folder.path as NSString).abbreviatingWithTildeInPath
        switch (error as? CocoaError)?.code {
        case .fileWriteNoPermission?, .fileWriteVolumeReadOnly?:
            return "Snappier can't write to \(folder). Choose another Library folder in Settings, or check the folder's permissions in Finder."
        case .fileWriteOutOfSpace?:
            return "The disk with \(folder) is full. Free some space and try again."
        case .fileNoSuchFile?, .fileWriteInvalidFileName?:
            return "Snappier can't save to \(folder). If it's on a disk that was disconnected, reconnect it or choose another Library folder in Settings."
        default:
            return error.localizedDescription
        }
    }

    fileprivate func showFailureAlert(title: String, error: Error) {
        let previousApp = NSRunningApplication.frontmostOtherThanSnappier()
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = Self.explanation(for: error, library: library)
        Log.capture.info("Alert: \(title, privacy: .public): \(alert.informativeText, privacy: .public)")
        alert.runModalInFront()
        previousApp?.reactivate()
    }
}

/// Waits until an app is active again, or until a timeout, whichever comes
/// first. Returns right away if the app is already active.
@MainActor
private final class ActivationWait {
    private var continuation: CheckedContinuation<Void, Never>?
    private var observer: NSObjectProtocol?
    private var timeoutTask: Task<Void, Never>?

    func run(for app: NSRunningApplication, timeout: Duration) async {
        guard !app.isActive else { return }
        let pid = app.processIdentifier
        let started = ContinuousClock.now
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            self.continuation = continuation
            observer = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let activated = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard activated?.processIdentifier == pid else { return }
                MainActor.assumeIsolated { self?.finish() }
            }
            timeoutTask = Task { [weak self] in
                try? await Task.sleep(for: timeout)
                guard !Task.isCancelled else { return }
                self?.finish()
            }
            // It may have become active before the observer was added.
            if app.isActive { finish() }
        }
        Log.capture.info("Waited \(Int((ContinuousClock.now - started) / .milliseconds(1)), privacy: .public) ms for the previous app to reactivate")
    }

    /// Removes the observer and timeout and resumes `run`. Later calls are ignored.
    private func finish() {
        guard let continuation else { return }
        self.continuation = nil
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        observer = nil
        timeoutTask?.cancel()
        timeoutTask = nil
        continuation.resume()
    }
}

// MARK: - Recordings

extension CaptureCoordinator {
    /// Border, countdown, then recording until a stop path or the 5-minute cap.
    fileprivate func record(_ target: RecordTarget) async {
        guard case .idle = recordingState else { return }
        let area = target.localRect.map { $0.offsetBy(dx: target.displayFrame.minX, dy: target.displayFrame.minY) } ?? target.displayFrame
        let indicator = RecordingIndicator(area: area)
        recordingState = .countingDown(indicator)
        onRecordingChange?(true)
        indicator.showBorder()
        guard await indicator.countdown(seconds: RecordingRules.countdownSeconds) else {
            Log.capture.info("Recording cancelled during the countdown")
            indicator.hide()
            recordingState = .idle
            onRecordingChange?(false)
            return
        }

        let startedAt = Date()
        let session: RecordingSession
        recordingState = .starting(indicator)
        stopRequestedWhileStarting = false
        do {
            session = RecordingSession(outputURL: try library.temporaryURL(for: .recording))
            session.onUnexpectedStop = { [weak self] _ in
                Task { await self?.stopRecording() }
            }
            let sourceRect = target.localRect.map {
                RecordingRules.sourceRect(forLocal: $0, displayHeight: target.displayFrame.height, scale: target.scale)
            }
            try await session.start(displayID: target.displayID, sourceRect: sourceRect, microphone: target.microphone, microphoneID: Preferences().microphoneID)
        } catch {
            Log.capture.error("Recording could not start: \(error.localizedDescription, privacy: .public)")
            indicator.hide()
            recordingState = .idle
            onRecordingChange?(false)
            if CaptureErrors.isPermissionError(error) {
                PermissionGate.showAccessNeededAlert()
            } else {
                showFailureAlert(title: "Couldn't start the recording", error: error)
            }
            return
        }
        // Checks can shorten the cap; only honored with the debug bridge on.
        let debugCap = UserDefaults.standard.bool(forKey: DebugBridge.defaultsKey)
            ? UserDefaults.standard.double(forKey: "debugRecordingCapSeconds") : 0
        let capDuration: Duration = debugCap > 0 ? .seconds(debugCap) : RecordingRules.maximumDuration
        let cap = Task { [weak self] in
            try? await Task.sleep(for: capDuration)
            guard !Task.isCancelled else { return }
            Log.capture.info("Recording reached its time cap")
            await self?.stopRecording()
        }
        recordingState = .recording(session, indicator, startedAt: startedAt, cap: cap)
        Log.capture.info("Recording started")
        Analytics.track(.capture(.recording, target.localRect == nil ? .fullScreen : .area))
        if stopRequestedWhileStarting {
            stopRequestedWhileStarting = false
            Log.capture.info("Stopping the Recording asked for while it started")
            await stopRecording()
        }
    }

    /// Any stop path: `⌘.`, the Record area shortcut, the menu bar icon, the
    /// cap, or the stream stopping by itself. During the countdown it cancels.
    func stopRecording() async {
        switch recordingState {
        case .idle, .stopping:
            return
        case .countingDown(let indicator):
            indicator.cancelCountdown()
            return
        case .starting:
            stopRequestedWhileStarting = true
            return
        case .recording(let session, let indicator, let startedAt, let cap):
            recordingState = .stopping
            cap.cancel()
            var stopError: Error?
            do {
                try await session.stop()
            } catch {
                stopError = error
            }
            indicator.hide()
            recordingState = .idle
            onRecordingChange?(false)
            await saveRecording(session.outputURL, startedAt: startedAt, stopError: stopError)
        }
    }

    /// Moves the finished MP4 into the Library and copies the file, so it
    /// pastes into Slack and the like.
    private func saveRecording(_ temp: URL, startedAt: Date, stopError: Error?) async {
        let size = (try? temp.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size > 0 else {
            try? FileManager.default.removeItem(at: temp)
            Log.capture.error("Recording produced no file: \(stopError?.localizedDescription ?? "unknown", privacy: .public)")
            showFailureAlert(title: "Couldn't save the recording", error: stopError ?? SaveError.encodingFailed)
            return
        }
        do {
            try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: temp.path)
            // The folder the Recording started in, even if Settings changed it since:
            // the rename can't cross volumes.
            let url = try Library(folder: temp.deletingLastPathComponent()).moveIntoPlace(temp, capturedAt: startedAt, kind: .recording)
            Log.capture.info("Saved recording (\(size, privacy: .public) bytes) to \(url.path, privacy: .public)")
            Toast.show(Clipboard.copyFile(url) ? "Recording saved" : "Saved, not copied", below: statusItem)
        } catch {
            Log.capture.error("Moving the recording into the Library failed: \(error.localizedDescription, privacy: .public)")
            showFailureAlert(title: "Couldn't save the recording", error: error)
        }
    }
}

