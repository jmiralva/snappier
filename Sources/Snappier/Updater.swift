import AppKit
import Sparkle

/// Keeps Snappier up to date with Sparkle. The feed URL and the public key
/// that every update must be signed with are in Info.plist (SUFeedURL,
/// SUPublicEDKey); scripts/make-appcast.sh writes the feed for a release.
///
/// Snappier lives in the menu bar, so a scheduled check that finds an update
/// also changes "Check for Updates…" in the status menu into "Update to X…",
/// in case the update alert ends up behind other apps' windows.
@MainActor
final class Updater: NSObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
    /// Feed override for testing an update end to end against a local server.
    /// Safe to honor: an update still needs a valid EdDSA signature.
    static let debugFeedURLKey = "debugFeedURL"

    private var controller: SPUStandardUpdaterController!

    /// Called with the version of an update the person hasn't looked at yet,
    /// or nil once they have (or the update session ends).
    var onPendingUpdateChange: (@MainActor (String?) -> Void)?

    override init() {
        super.init()
        controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: self,
            userDriverDelegate: self
        )
    }

    var updater: SPUUpdater { controller.updater }

    var automaticallyChecksForUpdates: Bool {
        get { updater.automaticallyChecksForUpdates }
        set { updater.automaticallyChecksForUpdates = newValue }
    }

    var canCheckForUpdates: Bool { updater.canCheckForUpdates }

    func checkForUpdates() {
        Log.app.info("Checking for updates")
        controller.checkForUpdates(nil)
    }

    /// For the debug bridge: a scheduled-style check with no UI unless an
    /// update is found.
    func checkInBackground() {
        Log.app.info("Checking for updates in the background")
        updater.checkForUpdatesInBackground()
    }

    // MARK: SPUUpdaterDelegate

    func feedURLString(for updater: SPUUpdater) -> String? {
        UserDefaults.standard.string(forKey: Self.debugFeedURLKey)
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        Log.app.info("Update available: \(item.displayVersionString, privacy: .public)")
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
        Log.app.info("No update available")
    }

    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        Log.app.info("Update check ended: \(error.localizedDescription, privacy: .public)")
    }

    func updater(_ updater: SPUUpdater, willInstallUpdate item: SUAppcastItem) {
        Log.app.info("Installing update \(item.displayVersionString, privacy: .public)")
    }

    // MARK: SPUStandardUserDriverDelegate (gentle reminders)

    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    nonisolated func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool,
        forUpdate update: SUAppcastItem,
        state: SPUUserUpdateState
    ) {
        guard !state.userInitiated else { return }
        let version = update.displayVersionString
        Task { @MainActor [weak self] in self?.onPendingUpdateChange?(version) }
    }

    nonisolated func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        Task { @MainActor [weak self] in self?.onPendingUpdateChange?(nil) }
    }

    nonisolated func standardUserDriverWillFinishUpdateSession() {
        Task { @MainActor [weak self] in self?.onPendingUpdateChange?(nil) }
    }
}
