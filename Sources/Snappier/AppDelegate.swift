import AppKit
import SnappierCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let didApplyDefaultLoginItemKey = "didApplyDefaultLoginItem"

    private let capturer = ScreenCapturer()
    private var statusItemController: StatusItemController?
    private var captureCoordinator: CaptureCoordinator?
    private var historyController: HistoryController?
    private var debugBridge: DebugBridge?
    private var settingsController: SettingsController?
    private var autoDeleter: AutoDeleter?
    private let updater = Updater()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        // Before applyDefaultLoginItemOnce sets its flag on a first run.
        Analytics.start(existingInstall: Self.ranBefore)
        if Bundle.main.url(forResource: "KeyboardShortcuts_KeyboardShortcuts", withExtension: "bundle") == nil {
            Log.app.error("KeyboardShortcuts resource bundle missing from Contents/Resources")
        }
        let onCaptureFullScreen: @MainActor () -> Void = { [weak self] in
            guard let coordinator = self?.captureCoordinator else { return }
            Task { await coordinator.captureFullScreen() }
        }
        let onCaptureArea: @MainActor () -> Void = { [weak self] in
            guard let coordinator = self?.captureCoordinator else { return }
            Task { await coordinator.captureArea() }
        }
        let onCaptureWindow: @MainActor () -> Void = { [weak self] in
            guard let coordinator = self?.captureCoordinator else { return }
            Task { await coordinator.captureWindow() }
        }
        let onCaptureText: @MainActor () -> Void = { [weak self] in
            guard let coordinator = self?.captureCoordinator else { return }
            Task { await coordinator.captureText() }
        }
        let statusItemController = StatusItemController()
        let onRecordArea: @MainActor () -> Void = { [weak self] in
            guard let coordinator = self?.captureCoordinator else { return }
            Task { await coordinator.toggleRecording() }
        }
        let onStopRecording: @MainActor () -> Void = { [weak self] in
            guard let coordinator = self?.captureCoordinator else { return }
            Task { await coordinator.stopRecording() }
        }
        Shortcuts.install(
            onCaptureArea: onCaptureArea,
            onCaptureWindow: onCaptureWindow,
            onCaptureText: onCaptureText,
            onRecordArea: onRecordArea,
            onCaptureAreaLastMode: { [weak self] in
                guard let coordinator = self?.captureCoordinator else { return }
                Task { await coordinator.captureAreaInLastMode() }
            },
            onCaptureFullScreen: onCaptureFullScreen,
            onOpenHistory: { [weak self] in
                guard let self, self.captureCoordinator?.isRecordingActive != true else { return }
                self.historyController?.toggle()
            },
            onStopRecording: onStopRecording
        )
        self.statusItemController = statusItemController
        let library = Library(folder: Preferences().libraryFolder)
        captureCoordinator = CaptureCoordinator(
            library: library,
            capturer: capturer,
            statusItem: statusItemController.statusItem
        )
        let textIndexer = TextIndexer()
        let historyController = HistoryController(
            library: library,
            statusItem: statusItemController.statusItem,
            indexer: textIndexer,
            actions: .init(
                captureArea: onCaptureArea,
                captureWindow: onCaptureWindow,
                captureFullScreen: onCaptureFullScreen,
                captureText: onCaptureText,
                recordArea: onRecordArea,
                edit: { [weak self] url in
                    guard let coordinator = self?.captureCoordinator else { return }
                    Task { await coordinator.editExisting(url) }
                },
                pasteImage: { [weak self] in
                    guard let coordinator = self?.captureCoordinator else { return }
                    Task { await coordinator.pasteFromClipboard() }
                },
                openSettings: { [weak self] in self?.settingsController?.open() }
            )
        )
        self.historyController = historyController
        let autoDeleter = AutoDeleter(library: library)
        autoDeleter.onSweep = { [weak self, weak historyController] in
            guard let self, let library = self.autoDeleter?.library else { return }
            textIndexer.update(with: library.items())
            if historyController?.isOpen == true { historyController?.reload() }
        }
        self.autoDeleter = autoDeleter
        let settingsController = SettingsController(autoDeleter: autoDeleter, updater: updater) { [weak self] folder in
            self?.libraryFolderDidChange(to: folder)
        }
        self.settingsController = settingsController
        statusItemController.onOpenSettings = { [weak settingsController] in settingsController?.open() }
        statusItemController.onOpenAbout = { [weak settingsController] in settingsController?.open(tab: .about) }
        statusItemController.onCheckForUpdates = { [weak updater] in updater?.checkForUpdates() }
        statusItemController.canCheckForUpdates = { [weak updater] in updater?.canCheckForUpdates ?? false }
        updater.onPendingUpdateChange = { [weak statusItemController] version in
            statusItemController?.setPendingUpdate(version: version)
        }
        statusItemController.onClick = { [weak self, weak historyController] in
            // While recording, the icon is a stop button.
            if let coordinator = self?.captureCoordinator, coordinator.isRecordingActive {
                Task { await coordinator.stopRecording() }
            } else {
                historyController?.toggle()
            }
        }
        captureCoordinator?.onRecordingChange = { [weak statusItemController, weak historyController] recording in
            statusItemController?.setRecording(recording)
            Shortcuts.setStopRecordingEnabled(recording)
            if recording { historyController?.close() }
        }
        Self.removeOrphanedCompanionFiles(in: library)
        Self.removeStaleTemporaryFiles(in: library)
        autoDeleter.start()
        // Catch up on text from Captures made while Snappier wasn't running.
        textIndexer.update(with: library.items())
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenParametersDidChange),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        debugBridge = DebugBridge(handlers: [
            "captureArea": { _ in onCaptureArea() },
            "captureWindow": { _ in onCaptureWindow() },
            "captureFullScreen": { _ in onCaptureFullScreen() },
            "captureText": { _ in onCaptureText() },
            "record": { _ in onRecordArea() },
            "stopRecording": { _ in onStopRecording() },
            "historySearch": { [weak historyController] info in historyController?.debugSearch(info["text"] ?? "") },
            "edit": { [weak self] info in
                guard let path = info["path"], let coordinator = self?.captureCoordinator else { return }
                Task { await coordinator.editExisting(URL(fileURLWithPath: path)) }
            },
            "history": { [weak historyController] info in
                switch info["action"] {
                case "open": historyController?.open()
                case "close": historyController?.close()
                case "scroll": historyController?.debugScroll(toY: info["y"].flatMap(Double.init).map { CGFloat($0) })
                default: historyController?.toggle()
                }
            },
            "historyState": { [weak historyController] _ in historyController?.logDebugState() },
            "historyMenu": { [weak historyController] info in historyController?.debugContextMenu(pick: info["pick"]) },
            "statusMenu": { [weak statusItemController] _ in statusItemController?.logMenuForDebug() },
            "settings": { [weak settingsController] info in
                switch info["action"] {
                case "open": settingsController?.open()
                case "close": settingsController?.close()
                case "set": settingsController?.debugSet(info)
                default: settingsController?.logDebugState()
                }
            },
            "shortcuts": { [weak settingsController] info in settingsController?.debugShortcuts(info) },
            "updates": { [weak updater] info in
                switch info["action"] {
                case "background": updater?.checkInBackground()
                default: updater?.checkForUpdates()
                }
            },
            // A real quit (unlike pkill), so Sparkle installs a downloaded update.
            "quit": { _ in NSApp.terminate(nil) },
            "autoDeleteSweep": { [weak self] _ in self?.autoDeleter?.sweep() },
            "about": { [weak settingsController] info in
                settingsController?.open(tab: .about)
                settingsController?.debugSet(info)
            },
        ])
        debugBridge?.startIfEnabled()
        applyDefaultLoginItemOnce()
        Task { [capturer] in await capturer.warmUp() }
    }

    /// Points everything that reads or writes Captures at the new folder.
    private func libraryFolderDidChange(to folder: URL) {
        let library = Library(folder: folder)
        captureCoordinator?.library = library
        historyController?.setLibrary(library)
        autoDeleter?.library = library
        autoDeleter?.sweep()
        Self.removeOrphanedCompanionFiles(in: library)
        Self.removeStaleTemporaryFiles(in: library)
    }

    /// Hidden files left by a save that was interrupted (Snappier quit or
    /// crashed mid-write). A day old means no save can still be using them.
    private static func removeStaleTemporaryFiles(in library: Library) {
        for url in library.staleTemporaryFiles() {
            do {
                try FileManager.default.removeItem(at: url)
                Log.history.info("Removed stale temporary file \(url.lastPathComponent, privacy: .public)")
            } catch {
                Log.history.error("Could not remove \(url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Companion files whose Rendered image was deleted or moved in Finder
    /// would never be cleaned up otherwise.
    private static func removeOrphanedCompanionFiles(in library: Library) {
        for url in library.orphanedCompanionFiles() {
            do {
                try FileManager.default.removeItem(at: url)
                Log.history.info("Removed orphaned Companion file \(url.lastPathComponent, privacy: .public)")
            } catch {
                Log.history.error("Could not remove \(url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Displays were added, removed, or rearranged: the cached shareable
    /// content may no longer match them.
    @objc private func screenParametersDidChange(_ notification: Notification) {
        Log.capture.info("Screen parameters changed; invalidating shareable content")
        Task { [capturer] in await capturer.invalidateContent() }
    }

    /// Snappier has run on this Mac before: every version since 1.0.0 sets
    /// one of these on its first run or first capture.
    private static var ranBefore: Bool {
        let defaults = UserDefaults.standard
        return [didApplyDefaultLoginItemKey, "overlay.lastKind", Preferences.Key.libraryFolder]
            .contains { defaults.object(forKey: $0) != nil }
    }

    /// Launch at login is on by default: turn it on the first time Snappier runs.
    /// The flag is only recorded on success, so a failed attempt retries next launch.
    private func applyDefaultLoginItemOnce() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: Self.didApplyDefaultLoginItemKey) else { return }
        do {
            try LoginItem.setEnabled(true)
            defaults.set(true, forKey: Self.didApplyDefaultLoginItemKey)
        } catch {
            Log.app.error("Could not turn on launch at login: \(error.localizedDescription, privacy: .public)")
        }
        Log.app.info("Login item status: \(LoginItem.statusName, privacy: .public)")
    }
}
