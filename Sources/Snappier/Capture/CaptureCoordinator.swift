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

    private let library: Library
    private let capturer: ScreenCapturer
    private let statusItem: NSStatusItem

    /// True from the moment a capture starts until its last alert or toast is shown.
    private(set) var isCapturing = false

    init(library: Library, capturer: ScreenCapturer, statusItem: NSStatusItem) {
        self.library = library
        self.capturer = capturer
        self.statusItem = statusItem
    }

    /// Captures the whole display under the cursor.
    func captureFullScreen() async {
        await run {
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
    }

    /// Freezes every display under the Overlay and captures the Selection,
    /// or the whole display on `Space`.
    func captureArea() async {
        await run { try await selectArea(logName: "Area") }
    }

    /// The Overlay in Area mode: the Selection, the whole display on `Space`,
    /// or nil when cancelled.
    private func selectArea(logName: String) async throws -> CapturedImage? {
        let displays = try await freezeDisplays()
        let outcome = await OverlayController(displays: displays, mode: .area).run()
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
            return cropped
        case .wholeDisplay(let displayID):
            Log.capture.info("Capturing the whole display \(displayID, privacy: .public)")
            return displays.first { $0.displayID == displayID }?.captured
        case .window, .cancelled:
            Log.capture.info("\(logName, privacy: .public) capture cancelled")
            return nil
        }
    }

    /// Freezes every display under the Overlay, highlights the window under
    /// the cursor, and captures the clicked window live.
    func captureWindow() async {
        await run {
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
                // The Overlay has just handed activation back. Capturing the
                // previous app's own window before it is active again would
                // show it inactive, with grey traffic lights.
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
        await run(stage: { try await selectArea(logName: "Text") }, then: { [weak self] captured in
            await self?.copyText(from: captured)
        })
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
    /// image, or `nil` when the user cancelled.
    private func run(_ stage: @MainActor () async throws -> CapturedImage?) async {
        await run(stage: stage, then: { [weak self] captured in await self?.finish(captured) })
    }

    private func run(
        stage: @MainActor () async throws -> CapturedImage?,
        then finish: @MainActor (CapturedImage) async -> Void
    ) async {
        guard !isCapturing else {
            Log.capture.info("Capture ignored: one is already in progress")
            return
        }
        isCapturing = true
        defer { isCapturing = false }

        guard PermissionGate.ensureScreenRecording() else { return }

        let captured: CapturedImage
        do {
            guard let result = try await stage() else { return }
            captured = result
        } catch {
            Log.capture.error("Capture failed: \(error.localizedDescription, privacy: .public)")
            if CaptureErrors.isPermissionError(error) {
                PermissionGate.showAccessNeededAlert()
            } else {
                showFailureAlert(title: "Couldn't take the screenshot", error: error)
            }
            return
        }

        await finish(captured)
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

    private func showFailureAlert(title: String, error: Error) {
        let previousApp = NSRunningApplication.frontmostOtherThanSnappier()
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        alert.runModal()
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
