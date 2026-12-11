import AppKit
import SwiftUI
import Testing
@testable import NotchLimits

extension Snapshots {
    @Test func activeTimerShowsOnTheCollapsedNotchAndKeepsTheExpandedPanelCompact() throws {
        var now = ContinuousClock.now
        let timer = FocusTimer(now: { now })
        timer.setOn(true)
        timer.start()
        now += .seconds(7 * 60 + 18)

        let model = NotchModel()
        let store = fixtureStore(focusTimer: timer)
        let view = NotchView(store: store, model: model, openSettings: {}, launchAtLogin: { true }, defaults: defaults)
            .frame(width: 460)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 14)
        try Snapshot.render(view, backdrop: true, appearance: nil, name: "focus-countdown-notch")
        model.expanded = true
        try Snapshot.render(view, backdrop: true, appearance: nil, name: "focus-compact-quotas")

        timer.pause()
        model.expanded = false
        model.floating = true
        try Snapshot.render(view.padding(.top, 8), backdrop: true, appearance: nil, name: "focus-countdown-floating-paused")
    }

    @Test func focusTimerInTheNotchAndFloatingPanel() throws {
        let now = ContinuousClock.now
        let timer = FocusTimer(now: { now })
        timer.setOn(true)
        let model = NotchModel()
        model.expanded = true
        let store = fixtureStore(focusTimer: timer)
        let view = NotchView(store: store, model: model, openSettings: {}, launchAtLogin: { true }, defaults: defaults)
            .environment(\.initialQuotaPanelSection, .pomodoro)
            .frame(width: 460)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 28)
        try Snapshot.render(view, backdrop: true, appearance: nil, name: "focus-timer-ready-notch")

        timer.start()
        timer.pause()
        model.floating = true
        try Snapshot.render(view.padding(.top, 8), backdrop: true, appearance: nil, name: "focus-timer-paused-floating")
    }

    @Test func focusTimerInTheMenuBarAndKeyboardPanel() throws {
        var now = ContinuousClock.now
        let timer = FocusTimer(now: { now })
        timer.setOn(true)
        let view = ContentView(store: fixtureStore(focusTimer: timer), launchAtLogin: true, defaults: defaults)
            .environment(\.initialQuotaPanelSection, .pomodoro)
        timer.start()
        now += .seconds(8 * 60 + 32)
        try Snapshot.render(view, backdrop: false, appearance: .aqua, name: "focus-timer-running-menu-bar")

        now += .seconds(17 * 60)
        try Snapshot.render(window: QuotaPanel.makePanel(view, maxHeight: 720), name: "focus-timer-complete-keyboard")
    }

    @Test func settingsWithFocusTimerEnabled() throws {
        let home = settingsHome()
        let model = AccountSettings(file: home.file, home: home.dir.path) { _ in }
        model.reload()
        let timer = FocusTimer()
        timer.setOn(true)
        let view = SettingsView(
            model: model,
            notifications: notifications(on: false),
            maxHeight: 1_250,
            defaults: defaults,
            focusTimer: timer,
            initialSection: .pomodoro
        )
        try Snapshot.render(window: SettingsWindow.makeWindow(view), name: "settings-focus-timer-enabled")
    }
}
