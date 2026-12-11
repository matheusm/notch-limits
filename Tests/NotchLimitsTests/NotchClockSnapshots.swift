import SwiftUI
import Testing
@testable import NotchLimits

extension Snapshots {
    @Test func clockInTheNotchAndFloatingPill() throws {
        defaults.set(true, forKey: notchClockKey)
        defaults.set(ClockCity.allCases.map(\.rawValue).joined(separator: ","), forKey: pinnedClockCitiesKey)
        let model = NotchModel()
        let store = fixtureStore(activityDefaults: defaults)
        let view = NotchView(store: store, model: model, openSettings: {}, defaults: defaults)
            .frame(width: 460)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 14)
        try Snapshot.render(view, backdrop: true, appearance: nil, name: "clock-notch")
        model.floating = true
        try Snapshot.render(view.padding(.top, 8), backdrop: true, appearance: nil, name: "clock-floating")
        model.expanded = true
        try Snapshot.render(view.padding(.top, 8), backdrop: true, appearance: nil, name: "clock-expanded")
        let menu = ContentView(store: store, launchAtLogin: true, defaults: defaults)
        try Snapshot.render(menu, backdrop: false, appearance: .aqua, name: "clock-menu-bar")
        try Snapshot.render(window: QuotaPanel.makePanel(menu, maxHeight: 720), name: "clock-keyboard")
    }

    @Test func clockSettingsShowsThePinnedZones() throws {
        defaults.set(true, forKey: notchClockKey)
        defaults.set(ClockCity.allCases.map(\.rawValue).joined(separator: ","), forKey: pinnedClockCitiesKey)
        let home = settingsHome()
        let settings = AccountSettings(file: home.file, home: home.dir.path) { _ in }
        settings.reload()
        let view = SettingsView(model: settings, notifications: notifications(on: false), defaults: defaults, initialSection: .notch)
        try Snapshot.render(window: SettingsWindow.makeWindow(view), name: "clock-settings")
    }
}
