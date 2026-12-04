import Foundation
import Testing
@testable import SnappierCore

@Suite struct UsageEventTests {
    private func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: "UsageEventTests-\(UUID().uuidString)")!
    }

    @Test func sharingUsageDataIsOnByDefaultAndCanBeTurnedOff() {
        let preferences = Preferences(defaults: makeDefaults())
        #expect(preferences.sharesUsageData)
        preferences.sharesUsageData = false
        #expect(!preferences.sharesUsageData)
    }

    @Test func captureEventsCarryOnlyTypeAndMode() {
        let event = UsageEvent.capture(.screenshot, .fullScreen)
        #expect(event.name == "capture")
        #expect(event.properties == ["type": "screenshot", "mode": "full_screen"])
        #expect(UsageEvent.capture(.recording, .area).properties == ["type": "recording", "mode": "area"])
        #expect(UsageEvent.historySearched.properties.isEmpty)
    }

    @Test func installIsReportedOnce() {
        let ledger = UsageLedger(defaults: makeDefaults())
        #expect(ledger.installEvent(existingInstall: false) == .installed(existing: false))
        #expect(ledger.installEvent(existingInstall: false) == nil)
        #expect(UsageEvent.installed(existing: true).properties == ["install": "existing"])
    }

    @Test func activeDayIsReportedOncePerLocalDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let ledger = UsageLedger(defaults: makeDefaults(), calendar: calendar)
        // 2026-12-04 09:00 and 23:30 Pacific, then 00:10 the next day.
        let morning = Date(timeIntervalSince1970: 1_796_403_600)
        #expect(ledger.activeDayEvent(now: morning) == .activeDay)
        #expect(ledger.activeDayEvent(now: morning.addingTimeInterval(14.5 * 3600)) == nil)
        #expect(ledger.activeDayEvent(now: morning.addingTimeInterval(15.2 * 3600)) == .activeDay)
    }
}
