import SwiftUI
import Testing
@testable import NotchLimits

extension Snapshots {
    @Test func focusUtilitiesInCollapsedAndExpandedPanels() throws {
        var now = ContinuousClock.now
        let utility = FocusUtility(now: { now })
        utility.setEnabled(true)
        utility.setNotesEnabled(true)
        utility.setChecklistEnabled(true)
        utility.setBreakMinutes(20)
        now += .seconds(1_200)
        utility.updateDeadlines()
        utility.setCountdownSeconds(7_200)
        utility.toggle(.countdown)
        utility.toggle(.stopwatch)
        utility.setPreferred(.countdown)

        let model = NotchModel()
        let store = fixtureStore(focusUtility: utility)
        let panel = NotchView(store: store, model: model, openSettings: {}, launchAtLogin: { true }, defaults: defaults)
            .environment(\.initialQuotaPanelSection, .pomodoro)
            .frame(width: 460)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 20)
        try Snapshot.render(panel, backdrop: true, appearance: nil, name: "focus-utility-notch")
        model.floating = true
        utility.setPreferred(.stopwatch)
        try Snapshot.render(panel.padding(.top, 8), backdrop: true, appearance: nil, name: "focus-utility-floating")
        try renderNotch(store, name: "focus-utility-panel", section: .pomodoro)
        let content = ContentView(store: store, launchAtLogin: true, defaults: defaults)
            .environment(\.initialQuotaPanelSection, .pomodoro)
        try Snapshot.render(content, backdrop: false, appearance: .aqua, name: "focus-utility-menu-bar")
        try Snapshot.render(window: QuotaPanel.makePanel(content, maxHeight: 720), name: "focus-utility-keyboard")
    }

    @Test func focusUtilitySettingsAndNotebook() throws {
        let utility = FocusUtility()
        utility.setEnabled(true)
        utility.setNotesEnabled(true)
        utility.setChecklistEnabled(true)
        utility.setBreakMinutes(45)
        utility.document.load()
        utility.document.saveNote("Outline the next release.\nCheck the English and Portuguese labels.")
        utility.document.addTask("Read the build log")
        utility.document.addTask("Review the notch panel")
        if let task = utility.document.tasks.first { utility.document.toggleTask(task.id) }
        let home = settingsHome()
        let model = AccountSettings(file: home.file, home: home.dir.path) { _ in }
        model.reload()
        let settings = SettingsView(
            model: model,
            notifications: notifications(on: false),
            maxHeight: 1_350,
            defaults: defaults,
            focusUtility: utility,
            initialSection: .pomodoro
        )
        try Snapshot.render(window: SettingsWindow.makeWindow(settings), name: "focus-utility-settings")
        let notebook = FocusUtilityNotebook(utility: utility)
        try Snapshot.render(window: FocusUtilityWindow.makeWindow(notebook), name: "focus-utility-notebook")
    }
}
