import Foundation
import Testing
@testable import NotchLimits

@MainActor
@Suite("Notch clock")
struct NotchClockTests {
    @Test func theFocusTimerTakesPriorityOverTheOptionalClock() {
        let defaults = UserDefaults(suiteName: "notch-clock-tests-\(UUID())")!
        let store = Store(accounts: [], autoRefresh: false, activityDefaults: defaults)
        #expect(store.activities.mode == .rings)
        defaults.set(true, forKey: notchClockKey)
        store.readActivityPreferences()
        #expect(store.activities.mode == .clock)
        store.focusTimer.setOn(true)
        store.focusTimer.start()
        store.reconcileActivities()
        #expect(store.activities.mode == .focus)
        defaults.set(false, forKey: notchClockKey)
        store.readActivityPreferences()
        #expect(store.activities.mode == .focus)
    }

    @Test func theFloatingClockAndTimerUseTheSameCompactWidth() {
        let model = NotchModel()
        model.floating = true
        let usual = model.collapsedWidth(accountCount: 1, mode: .rings)
        let clock = model.collapsedWidth(accountCount: 1, mode: .clock)
        #expect(clock > usual)
        #expect(clock == model.collapsedWidth(accountCount: 1, mode: .focus))
    }

    @Test func theClockUsesTheSelectedZonesDaylightSavingRules() throws {
        let context = ISO8601DateFormatter()
        let january = try #require(context.date(from: "2026-01-15T12:00:00Z"))
        let july = try #require(context.date(from: "2026-07-15T12:00:00Z"))
        let locale = Locale(identifier: "en_GB")
        #expect(notchClockTime(january, zone: .gmt, locale: locale) == "12:00")
        #expect(notchClockTime(january, zone: ClockCity.newYork.zone, locale: locale) == "07:00")
        #expect(notchClockTime(july, zone: ClockCity.newYork.zone, locale: locale) == "08:00")
    }

    @Test func pinsPreserveTheOldReferenceAndCanBeCleared() {
        #expect(pinnedClockCities(nil, reference: .tokyo) == [.tokyo])
        let both = toggledClockCity(.utc, saved: nil, reference: .tokyo)
        #expect(pinnedClockCities(both, reference: .tokyo) == [.utc, .tokyo])
        let tokyo = toggledClockCity(.utc, saved: both, reference: .tokyo)
        let cleared = toggledClockCity(.tokyo, saved: tokyo, reference: .tokyo)
        #expect(pinnedClockCities(cleared, reference: .tokyo).isEmpty)
    }

    @Test func pinsIgnoreUnknownAndRepeatedZoneIdentifiers() {
        let saved = "invalid,\(ClockCity.london.rawValue),\(ClockCity.london.rawValue)"
        #expect(pinnedClockCities(saved, reference: .utc) == [.london])
    }
}
