import AVFoundation
import AppKit
import ServiceManagement
import SnappierCore
import SwiftUI

/// The Settings window. A non-activating panel like History and the Editor,
/// so it takes clicks and keys even when macOS won't activate Snappier.
@MainActor
final class SettingsController: NSObject, NSWindowDelegate {
    private var panel: NSPanel?
    private let model: SettingsModel

    init(onLibraryFolderChange: @escaping @MainActor (URL) -> Void) {
        let model = SettingsModel(onLibraryFolderChange: onLibraryFolderChange)
        self.model = model
        super.init()
        // Rows come and go (Use Default, the approval note): refit after each change.
        model.onLayoutChange = { [weak self] in
            DispatchQueue.main.async { self?.fitToContent() }
        }
    }

    var isOpen: Bool { panel?.isVisible == true }

    func open() {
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

    /// Resizes the window to its content, keeping the top edge in place.
    private func fitToContent() {
        guard let panel, let hosting = panel.contentViewController as? NSHostingController<SettingsView> else { return }
        let size = hosting.sizeThatFits(in: NSSize(width: 480, height: 10_000))
        guard size.height > 0, size != panel.contentLayoutRect.size else { return }
        let top = panel.frame.maxY
        panel.setContentSize(size)
        panel.setFrameTopLeftPoint(NSPoint(x: panel.frame.minX, y: top))
    }

    /// For the debug bridge: lists the current values.
    func logDebugState() {
        model.refresh()
        Log.app.info("Settings: folder=\(self.model.libraryPath, privacy: .public) shutter=\(self.model.shutterSound, privacy: .public) login=\(self.model.launchAtLogin, privacy: .public) mic=\(self.model.microphoneID, privacy: .public) mics=\(self.model.microphones.map(\.name).joined(separator: "|"), privacy: .public)")
    }

    /// For the debug bridge: sets a value as if the control were used.
    func debugSet(_ info: [String: String]) {
        if let value = info["shutter"] { model.shutterSound = value == "1" }
        if let path = info["folder"] { model.setLibraryFolder(path == "default" ? Library.defaultFolder : URL(fileURLWithPath: path)) }
        if let mic = info["mic"] { model.microphoneID = mic }
        fitToContent()
        if let x = info["x"].flatMap(Double.init), let y = info["y"].flatMap(Double.init) {
            panel?.setFrameTopLeftPoint(NSPoint(x: x, y: y))
        }
        logDebugState()
    }

    private func makePanel() -> NSPanel {
        let panel = SettingsPanel(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 360),
            styleMask: [.titled, .closable, .nonactivatingPanel],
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
        let hosting = NSHostingController(rootView: SettingsView(model: model))
        hosting.sizingOptions = [.preferredContentSize]
        panel.contentViewController = hosting
        return panel
    }
}

/// Closes on Esc and ⌘W like a regular Settings window.
private final class SettingsPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        orderOut(nil)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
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
    private let onLibraryFolderChange: @MainActor (URL) -> Void

    var onLayoutChange: (@MainActor () -> Void)?

    @Published private(set) var libraryPath = ""
    @Published private(set) var isDefaultFolder = true {
        didSet { if oldValue != isDefaultFolder { onLayoutChange?() } }
    }
    @Published private(set) var launchAtLogin = false
    @Published private(set) var launchAtLoginNeedsApproval = false {
        didSet { if oldValue != launchAtLoginNeedsApproval { onLayoutChange?() } }
    }
    @Published private(set) var microphones: [Microphone] = []

    @Published var shutterSound = true {
        didSet { preferences.playsShutterSound = shutterSound }
    }

    /// Empty means the system default.
    @Published var microphoneID = "" {
        didSet { preferences.microphoneID = microphoneID }
    }

    init(onLibraryFolderChange: @escaping @MainActor (URL) -> Void) {
        self.onLibraryFolderChange = onLibraryFolderChange
        refresh()
    }

    func refresh() {
        let folder = preferences.libraryFolder
        libraryPath = (folder.path as NSString).abbreviatingWithTildeInPath
        isDefaultFolder = preferences.isUsingDefaultLibraryFolder
        shutterSound = preferences.playsShutterSound
        launchAtLogin = LoginItem.isEnabled
        launchAtLoginNeedsApproval = SMAppService.mainApp.status == .requiresApproval
        microphones = Self.availableMicrophones()
        let saved = preferences.microphoneID ?? ""
        // A saved mic that is unplugged still shows, so the choice isn't lost.
        if !saved.isEmpty, !microphones.contains(where: { $0.id == saved }) {
            microphones.append(Microphone(id: saved, name: "Unavailable microphone"))
        }
        microphoneID = saved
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

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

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
        .padding(20)
        .frame(width: 480, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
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
