@preconcurrency import Aptabase
import Foundation
import SnappierCore

/// Anonymous usage counts, sent to Aptabase when "Share anonymous usage
/// data" is on in Settings › About (it is by default). Only the events in
/// `UsageEvent` are sent, plus what Aptabase adds to every event: app and
/// macOS version, language, and Mac model. Aptabase derives the country from
/// the IP address without storing it. No identifier is stored on the Mac.
@MainActor
enum Analytics {
    /// Aptabase's App Key for Snappier. Not a secret: it only lets an app
    /// send events. Empty turns analytics off entirely.
    static let appKey = "A-US-8403916316"

    private static var started = false
    private static let ledger = UsageLedger()

    private static var isOn: Bool {
        !appKey.isEmpty && Preferences().sharesUsageData
    }

    /// Call once at launch, before anything Snappier writes on its first run.
    /// `existingInstall` says whether Snappier ran on this Mac before.
    static func start(existingInstall: Bool) {
        guard !appKey.isEmpty else { return }
        // Used up even when sharing is off, so turning it on later doesn't
        // count this Mac as a new install.
        let install = ledger.installEvent(existingInstall: existingInstall)
        guard isOn else {
            Log.app.info("Usage data: off")
            return
        }
        startClient()
        if let install { send(install) }
        send(.appStarted)
    }

    /// A capture or a History visit: also counts the day as active.
    static func track(_ event: UsageEvent) {
        guard isOn else { return }
        startClient()
        if let day = ledger.activeDayEvent() { send(day) }
        send(event)
    }

    /// Settings › About: turning it back on starts counting again from now.
    static func setSharing(_ on: Bool) {
        Preferences().sharesUsageData = on
        Log.app.info("Usage data \(on ? "on" : "off", privacy: .public)")
    }

    private static func startClient() {
        guard !started else { return }
        started = true
        Aptabase.shared.initialize(appKey: appKey)
    }

    private static func send(_ event: UsageEvent) {
        Log.app.info("Usage event \(event.name, privacy: .public) \(event.properties.description, privacy: .public)")
        Aptabase.shared.trackEvent(event.name, with: event.properties)
    }
}
