import AppKit
import SnappierCore

/// Moves Captures past the auto-delete period to the Trash, at launch and
/// once an hour, when auto-delete is on.
@MainActor
final class AutoDeleter {
    static let sweepInterval: TimeInterval = 3600

    var library: Library
    /// After a sweep that moved something, so History and the text index catch up.
    var onSweep: (@MainActor () -> Void)?
    private var timer: Timer?

    init(library: Library) {
        self.library = library
    }

    func start() {
        sweep()
        timer?.invalidate()
        let timer = Timer(timeInterval: Self.sweepInterval, repeats: true) { _ in
            MainActor.assumeIsolated { [weak self] in self?.sweep() }
        }
        timer.tolerance = 60
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// The Captures that a period of `days` would move to the Trash now.
    func expired(days: Int, now: Date = Date()) -> [CaptureItem] {
        AutoDelete.expired(library.items(), days: days, now: now, isKept: KeptMarker.isKept)
    }

    /// Moves expired Captures (and their Companion files) to the Trash.
    /// Does nothing while auto-delete is off.
    @discardableResult
    func sweep(now: Date = Date()) -> Int {
        guard let days = Preferences().activeAutoDeleteDays else { return 0 }
        var moved = 0
        for item in expired(days: days, now: now) {
            do {
                try library.moveToTrash(item.url)
                moved += 1
            } catch {
                Log.history.error("Auto-delete could not trash \(item.url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
        Log.history.info("Auto-delete (\(AutoDelete.periodText(days: days), privacy: .public)) moved \(moved, privacy: .public) Capture(s) to the Trash")
        if moved > 0 { onSweep?() }
        return moved
    }
}
