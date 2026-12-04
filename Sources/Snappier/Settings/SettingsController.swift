import AVFoundation
import AppKit
import Combine
import ServiceManagement
import SnappierCore
import Sparkle
import SwiftUI

/// The Settings window. A non-activating panel like History and the Editor,
/// so it takes clicks and keys even when macOS won't activate Snappier.
@MainActor
final class SettingsController: NSObject, NSWindowDelegate {
    private var panel: NSPanel?
    private let model: SettingsModel
    private let shortcuts = ShortcutsModel()

    init(autoDeleter: AutoDeleter, updater: Updater, onLibraryFolderChange: @escaping @MainActor (URL) -> Void) {
        let model = SettingsModel(autoDeleter: autoDeleter, updater: updater, onLibraryFolderChange: onLibraryFolderChange)
        self.model = model
        super.init()
        // Rows come and go (Use Default, the approval note): refit after each change.
        model.onLayoutChange = { [weak self] in
            DispatchQueue.main.async { self?.fitToContent() }
        }
        shortcuts.onLayoutChange = model.onLayoutChange
    }

    var isOpen: Bool { panel?.isVisible == true }

    /// Opens on the given tab, or the last one used. About is only
    /// remembered when asked for: "Settings…" goes back to General.
    func open(tab: SettingsTab? = nil) {
        if let tab {
            model.tab = tab
        } else if model.tab == .about {
            model.tab = .general
        }
        model.refresh()
        let panel = self.panel ?? makePanel()
        self.panel = panel
        fitToContent()
        if !panel.isVisible { panel.center() }
        NSApp.activate()
        panel.orderFrontRegardless()
        panel.makeKey()
        Log.app.info("Settings opened")
    }

    func close() {
        panel?.orderOut(nil)
    }

    /// Leaving Settings ends any shortcut recording, so global shortcuts
    /// don't stay paused while the person is elsewhere.
    func windowDidResignKey(_ notification: Notification) {
        panel?.makeFirstResponder(nil)
    }

    /// Sets the height for the current tab, keeping the width the person
    /// chose and the top edge in place. General fits its content; Shortcuts
    /// is a long list, so it starts at a comfortable height and scrolls.
    private func fitToContent() {
        guard let panel else { return }
        let width = max(panel.contentLayoutRect.width, SettingsView.minWidth)
        let height: CGFloat
        switch model.tab {
        case .general:
            let measure = NSHostingController(rootView: GeneralSettingsView(model: model).frame(width: width - 2 * SettingsView.padding))
            height = measure.sizeThatFits(in: NSSize(width: width, height: 10_000)).height + SettingsView.chromeHeight
        case .shortcuts:
            height = SettingsView.shortcutsHeight
        case .about:
            let measure = NSHostingController(rootView: AboutSettingsView(model: model).frame(width: width - 2 * SettingsView.padding))
            height = measure.sizeThatFits(in: NSSize(width: width, height: 10_000)).height + SettingsView.chromeHeight
        }
        let visible = panel.screen?.visibleFrame.height ?? 900
        let size = NSSize(width: width, height: min(max(height, SettingsView.minHeight), visible - 40))
        guard size != panel.contentLayoutRect.size else { return }
        let top = panel.frame.maxY
        panel.setContentSize(size)
        panel.setFrameTopLeftPoint(NSPoint(x: panel.frame.minX, y: top))
    }

    /// For the debug bridge: lists the current values.
    func logDebugState() {
        model.refresh()
        Log.app.info("Settings: autoDelete=\(self.model.autoDeleteOn, privacy: .public)/\(self.model.autoDeleteDays, privacy: .public) folder=\(self.model.libraryPath, privacy: .public) shutter=\(self.model.shutterSound, privacy: .public) updates=\(self.model.checksForUpdates, privacy: .public) usage=\(self.model.sharesUsageData, privacy: .public) login=\(self.model.launchAtLogin, privacy: .public) mic=\(self.model.microphoneID, privacy: .public) mics=\(self.model.microphones.map(\.name).joined(separator: "|"), privacy: .public)")
    }

    /// For the debug bridge: Settings › Shortcuts.
    func debugShortcuts(_ info: [String: String]) {
        let row = info["row"] ?? ""
        switch info["action"] {
        case "record":
            guard let event = DebugBridge.keyEvent(info, window: panel) else { return }
            shortcuts.record(event, for: row)
        case "replace": shortcuts.replace(row)
        case "anyway": shortcuts.saveAnyway(row)
        case "cancel": shortcuts.dismissNotice(row)
        case "clear": shortcuts.clear(row)
        case "reset": shortcuts.reset(row)
        case "resetAll": shortcuts.resetAll()
        default: break
        }
        Log.app.info("Shortcuts: \(self.shortcuts.debugState(), privacy: .public)")
    }

    /// For the debug bridge: sets a value as if the control were used.
    func debugSet(_ info: [String: String]) {
        if let value = info["shutter"] { model.shutterSound = value == "1" }
        if let value = info["updates"] { model.checksForUpdates = value == "1" }
        if let value = info["usage"] { model.sharesUsageData = value == "1" }
        if let path = info["folder"] { model.setLibraryFolder(path == "default" ? Library.defaultFolder : URL(fileURLWithPath: path)) }
        if let mic = info["mic"] { model.microphoneID = mic }
        if let tab = info["tab"].flatMap(SettingsTab.init(rawValue:)) { model.tab = tab }
        if let value = info["autoDelete"] { model.setAutoDelete(value == "1") }
        if let days = info["days"].flatMap(Int.init) { model.setAutoDeleteDays(days) }
        fitToContent()
        if let w = info["w"].flatMap(Double.init), let h = info["h"].flatMap(Double.init) {
            panel?.setContentSize(NSSize(width: w, height: h))
        }
        if let x = info["x"].flatMap(Double.init), let y = info["y"].flatMap(Double.init) {
            panel?.setFrameTopLeftPoint(NSPoint(x: x, y: y))
        }
        logDebugState()
    }

    private func makePanel() -> NSPanel {
        let panel = SettingsPanel(
            contentRect: NSRect(x: 0, y: 0, width: SettingsView.defaultWidth, height: 420),
            styleMask: [.titled, .closable, .resizable, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.title = "Snappier Settings"
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.delegate = self
        panel.contentMinSize = NSSize(width: SettingsView.minWidth, height: SettingsView.minHeight)
        let hosting = NSHostingController(rootView: SettingsView(model: model, shortcuts: shortcuts))
        // The window sets its own size (fitToContent, or the person dragging
        // an edge); SwiftUI fills it.
        hosting.sizingOptions = []
        panel.contentViewController = hosting
        panel.setContentSize(NSSize(width: SettingsView.defaultWidth, height: 420))
        return panel
    }
}

/// Closes on Esc and ⌘W like a regular Settings window.
private final class SettingsPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    override func orderOut(_ sender: Any?) {
        makeFirstResponder(nil)
        super.orderOut(sender)
    }

    override func cancelOperation(_ sender: Any?) {
        orderOut(nil)
    }

    override func keyDown(with event: NSEvent) {
        // Esc while recording cancels the recording, not the window.
        if event.keyCode == 53, let recorder = firstResponder as? ShortcutRecorderField, recorder.isRecording {
            recorder.keyDown(with: event)
            return
        }
        super.keyDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // A shortcut being recorded gets every key, ⌘W included.
        if let recorder = firstResponder as? ShortcutRecorderField, recorder.isRecording {
            recorder.keyDown(with: event)
            return true
        }
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command, event.charactersIgnoringModifiers == "w" {
            orderOut(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

struct Microphone: Hashable, Identifiable {
    let id: String
    let name: String
}

@MainActor
final class SettingsModel: ObservableObject {
    private let preferences = Preferences()
    private let autoDeleter: AutoDeleter
    private let updater: Updater
    private let onLibraryFolderChange: @MainActor (URL) -> Void

    var onLayoutChange: (@MainActor () -> Void)?

    @Published var tab = SettingsTab.general {
        didSet { if oldValue != tab { onLayoutChange?() } }
    }

    @Published private(set) var libraryPath = ""
    @Published private(set) var isDefaultFolder = true {
        didSet { if oldValue != isDefaultFolder { onLayoutChange?() } }
    }
    @Published private(set) var launchAtLogin = false
    @Published private(set) var launchAtLoginNeedsApproval = false {
        didSet { if oldValue != launchAtLoginNeedsApproval { onLayoutChange?() } }
    }
    @Published private(set) var microphones: [Microphone] = []
    @Published private(set) var autoDeleteOn = false {
        didSet { if oldValue != autoDeleteOn { onLayoutChange?() } }
    }
    @Published private(set) var autoDeleteDays = AutoDelete.defaultDays
    /// Custom is showing even when its value matches a preset, once picked.
    @Published private(set) var autoDeleteCustom = false {
        didSet { if oldValue != autoDeleteCustom { onLayoutChange?() } }
    }

    /// False while an update check runs, so the button can't start another.
    @Published private(set) var canCheckForUpdates = true

    @Published var checksForUpdates = true {
        didSet { if updater.automaticallyChecksForUpdates != checksForUpdates { updater.automaticallyChecksForUpdates = checksForUpdates } }
    }

    @Published var shutterSound = true {
        didSet { preferences.playsShutterSound = shutterSound }
    }

    @Published var sharesUsageData = true {
        didSet { if oldValue != sharesUsageData { Analytics.setSharing(sharesUsageData) } }
    }

    /// Empty means the system default.
    @Published var microphoneID = "" {
        didSet { preferences.microphoneID = microphoneID }
    }

    init(autoDeleter: AutoDeleter, updater: Updater, onLibraryFolderChange: @escaping @MainActor (URL) -> Void) {
        self.autoDeleter = autoDeleter
        self.updater = updater
        self.onLibraryFolderChange = onLibraryFolderChange
        updater.updater.publisher(for: \.canCheckForUpdates)
            .receive(on: DispatchQueue.main)
            .assign(to: &$canCheckForUpdates)
        refresh()
    }

    func checkForUpdates() {
        updater.checkForUpdates()
    }

    func refresh() {
        let folder = preferences.libraryFolder
        libraryPath = (folder.path as NSString).abbreviatingWithTildeInPath
        isDefaultFolder = preferences.isUsingDefaultLibraryFolder
        shutterSound = preferences.playsShutterSound
        sharesUsageData = preferences.sharesUsageData
        checksForUpdates = updater.automaticallyChecksForUpdates
        launchAtLogin = LoginItem.isEnabled
        launchAtLoginNeedsApproval = SMAppService.mainApp.status == .requiresApproval
        microphones = Self.availableMicrophones()
        let saved = preferences.microphoneID ?? ""
        // A saved mic that is unplugged still shows, so the choice isn't lost.
        if !saved.isEmpty, !microphones.contains(where: { $0.id == saved }) {
            microphones.append(Microphone(id: saved, name: "Unavailable microphone"))
        }
        microphoneID = saved
        autoDeleteOn = preferences.autoDeleteEnabled
        autoDeleteDays = preferences.autoDeleteDays
        if !AutoDelete.presetDays.contains(autoDeleteDays) { autoDeleteCustom = true }
    }

    // MARK: Auto-delete

    /// Turning it on uses the saved period (7 days the first time).
    func setAutoDelete(_ on: Bool) {
        guard on != preferences.autoDeleteEnabled else { return }
        if on {
            guard confirmTrashing(days: preferences.autoDeleteDays) else { return refresh() }
        }
        preferences.autoDeleteEnabled = on
        refresh()
        Log.app.info("Auto-delete \(on ? "on" : "off", privacy: .public), \(AutoDelete.periodText(days: self.autoDeleteDays), privacy: .public)")
        if on { autoDeleter.sweep() }
    }

    /// A preset (1, 7, 30) or a custom number of days.
    func setAutoDeleteDays(_ days: Int) {
        let days = AutoDelete.clampedDays(days)
        let old = preferences.autoDeleteDays
        guard days != old else { return refresh() }
        // Only a shorter period can move more Captures to the Trash right away.
        if preferences.autoDeleteEnabled, days < old {
            guard confirmTrashing(days: days) else { return refresh() }
        }
        preferences.autoDeleteDays = days
        refresh()
        Log.app.info("Auto-delete period set to \(AutoDelete.periodText(days: days), privacy: .public)")
        if preferences.autoDeleteEnabled { autoDeleter.sweep() }
    }

    func chooseCustomPeriod(_ custom: Bool) {
        autoDeleteCustom = custom
    }

    /// Asks before a change that moves Captures to the Trash right away.
    /// True when nothing would move, or the person agreed.
    private func confirmTrashing(days: Int) -> Bool {
        let count = autoDeleter.expired(days: days).count
        guard count > 0 else { return true }
        let alert = NSAlert()
        alert.messageText = "This will move \(count == 1 ? "1 capture" : "\(count) captures") to the Trash. Continue?"
        alert.informativeText = "They're older than \(AutoDelete.periodText(days: days)). Kept captures stay."
        alert.addButton(withTitle: "Move to Trash").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        Log.app.info("Asking before auto-delete moves \(count, privacy: .public) Capture(s)")
        return alert.runModalInFront() == .alertFirstButtonReturn
    }

    func setLaunchAtLogin(_ on: Bool) {
        if launchAtLoginNeedsApproval {
            SMAppService.openSystemSettingsLoginItems()
            return
        }
        do {
            try LoginItem.setEnabled(on)
        } catch {
            Log.app.error("Could not set launch at login to \(on, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
        refresh()
        if launchAtLoginNeedsApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    func chooseLibraryFolder() {
        let openPanel = NSOpenPanel()
        openPanel.canChooseDirectories = true
        openPanel.canChooseFiles = false
        openPanel.canCreateDirectories = true
        openPanel.allowsMultipleSelection = false
        openPanel.prompt = "Use Folder"
        openPanel.message = "Choose where Snappier saves captures."
        openPanel.directoryURL = preferences.libraryFolder
        NSApp.activate()
        // Above the floating Settings window and other apps, even if
        // Snappier isn't active.
        openPanel.level = .modalPanel
        guard openPanel.runModal() == .OK, let url = openPanel.url else { return }
        setLibraryFolder(url)
    }

    func setLibraryFolder(_ url: URL) {
        preferences.libraryFolder = url
        refresh()
        Log.app.info("Library folder set to \(self.preferences.libraryFolder.path, privacy: .public)")
        onLibraryFolderChange(preferences.libraryFolder)
    }

    func showLibraryFolder() {
        let folder = preferences.libraryFolder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }

    private static func availableMicrophones() -> [Microphone] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external],
            mediaType: .audio,
            position: .unspecified
        ).devices.map { Microphone(id: $0.uniqueID, name: $0.localizedName) }
    }
}

enum SettingsTab: String, CaseIterable {
    case general, shortcuts, about
}

struct SettingsView: View {
    static let defaultWidth: CGFloat = 520
    static let minWidth: CGFloat = 460
    static let minHeight: CGFloat = 320
    static let shortcutsHeight: CGFloat = 640
    static let padding: CGFloat = 20
    /// Padding plus the tab picker above the content.
    static let chromeHeight: CGFloat = 2 * padding + 24 + 14
    @ObservedObject var model: SettingsModel
    let shortcuts: ShortcutsModel

    var body: some View {
        VStack(spacing: 14) {
            Picker("", selection: $model.tab) {
                Text("General").tag(SettingsTab.general)
                Text("Shortcuts").tag(SettingsTab.shortcuts)
                Text("About").tag(SettingsTab.about)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            switch model.tab {
            case .general:
                ScrollView {
                    GeneralSettingsView(model: model)
                }
                .scrollBounceBehavior(.basedOnSize)
            case .shortcuts:
                ShortcutsSettingsView(model: shortcuts)
            case .about:
                ScrollView {
                    AboutSettingsView(model: model)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .padding(Self.padding)
        .frame(minWidth: Self.minWidth, maxWidth: .infinity, minHeight: Self.minHeight, maxHeight: .infinity, alignment: .top)
    }
}

struct GeneralSettingsView: View {
    @ObservedObject var model: SettingsModel

    private var autoDeleteFooter: String {
        model.autoDeleteOn
            ? "Captures older than \(AutoDelete.periodText(days: model.autoDeleteDays)) move to the Trash. Kept captures (K in History) stay."
            : "Captures stay until you delete them."
    }

    var body: some View {
        // Laid out by hand rather than with a grouped Form: a Form scrolls
        // and won't report its full height, so the window would cut it off.
        VStack(alignment: .leading, spacing: 18) {
            SettingsSection("Library", footer: "New captures go to this folder. Captures already saved stay where they are.") {
                SettingsRow("Save captures to") {
                    Text(model.libraryPath)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(.secondary)
                        .help(model.libraryPath)
                    Button("Change…") { model.chooseLibraryFolder() }
                }
                Divider()
                HStack {
                    Button("Show in Finder") { model.showLibraryFolder() }
                    if !model.isDefaultFolder {
                        Button("Use Default") { model.setLibraryFolder(Library.defaultFolder) }
                    }
                    Spacer()
                }
            }
            SettingsSection("General", footer: model.launchAtLoginNeedsApproval ? "Launch at login is turned off in System Settings › General › Login Items." : nil) {
                SettingsRow("Launch at login") {
                    Toggle("", isOn: Binding(
                        get: { model.launchAtLogin },
                        set: { model.setLaunchAtLogin($0) }
                    ))
                    .toggleStyle(.switch)
                    .labelsHidden()
                }
                Divider()
                SettingsRow("Play shutter sound") {
                    Toggle("", isOn: $model.shutterSound)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
            }
            SettingsSection("Auto-delete", footer: autoDeleteFooter) {
                SettingsRow("Auto-delete old captures") {
                    Toggle("", isOn: Binding(get: { model.autoDeleteOn }, set: { model.setAutoDelete($0) }))
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                if model.autoDeleteOn {
                    Divider()
                    SettingsRow("Move to the Trash after") {
                        Picker("", selection: Binding(
                            get: { model.autoDeleteCustom ? 0 : model.autoDeleteDays },
                            set: { choice in
                                if choice == 0 {
                                    model.chooseCustomPeriod(true)
                                } else {
                                    model.chooseCustomPeriod(false)
                                    model.setAutoDeleteDays(choice)
                                }
                            }
                        )) {
                            ForEach(AutoDelete.presetDays, id: \.self) { days in
                                Text(AutoDelete.periodText(days: days)).tag(days)
                            }
                            Text("Custom").tag(0)
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                    if model.autoDeleteCustom {
                        Divider()
                        SettingsRow("Days (1–365)") {
                            CustomDaysField(days: model.autoDeleteDays) { model.setAutoDeleteDays($0) }
                        }
                    }
                }
            }
            SettingsSection("Recordings", footer: "Used when the mic is on (press M in the Overlay).") {
                SettingsRow("Microphone") {
                    Picker("", selection: $model.microphoneID) {
                        Text("System default").tag("")
                        ForEach(model.microphones) { mic in
                            Text(mic.name).tag(mic.id)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// A titled group of rows on a rounded background, like System Settings.
struct SettingsSection<Content: View>: View {
    let title: String
    let footer: String?
    @ViewBuilder let content: Content

    init(_ title: String, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.headline)
                .padding(.leading, 4)
            VStack(alignment: .leading, spacing: 10) {
                content
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 8).fill(.quaternary.opacity(0.5)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary))
            if let footer {
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// A label on the left and its controls on the right.
struct SettingsRow<Content: View>: View {
    let label: String
    @ViewBuilder let content: Content

    init(_ label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
            Spacer(minLength: 12)
            content
        }
    }
}

/// A number field with a stepper for the custom auto-delete period. The
/// value applies on Return or when the field loses focus, not per keystroke,
/// so typing "30" doesn't briefly mean 3 days.
private struct CustomDaysField: View {
    let days: Int
    let commit: (Int) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 4) {
            TextField("", text: $text)
                .frame(width: 48)
                .multilineTextAlignment(.trailing)
                .focused($focused)
                .onSubmit(apply)
                .onChange(of: focused) { _, isFocused in if !isFocused { apply() } }
            Stepper("", value: Binding(get: { days }, set: { commit($0) }), in: AutoDelete.customRange)
                .labelsHidden()
        }
        .onAppear { text = String(days) }
        .onChange(of: days) { _, newValue in text = String(newValue) }
    }

    private func apply() {
        guard let value = Int(text.trimmingCharacters(in: .whitespaces)) else {
            text = String(days)
            return
        }
        commit(value)
        text = String(AutoDelete.clampedDays(value))
    }
}
