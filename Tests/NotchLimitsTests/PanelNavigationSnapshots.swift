import SwiftUI
import Testing
@testable import NotchLimits

extension Snapshots {
    @Test func theMenuBarPanelHighlightsTheSelectedTab() throws {
        let store = fixtureStore()
        let panel = ContentView(store: store, launchAtLogin: true, defaults: defaults)
            .environment(\.initialQuotaPanelSection, .clipboard)
        try Snapshot.render(panel, backdrop: false, appearance: .darkAqua, name: "menu-bar-navigation-clipboard")
    }

    @Test func usersCanFindPomodoroAndClipboardBeforeEnablingEither() throws {
        let store = fixtureStore()
        try renderNotch(store, name: "notch-pomodoro-off", section: .pomodoro)
        try renderNotch(store, name: "notch-clipboard-off", section: .clipboard)
    }

    @Test func theEnabledShelfOffersADropTargetFromQuotas() throws {
        defaults.set(true, forKey: FileShelf.preferenceKey)
        try renderNotch(fixtureStore(), name: "notch-quotas-file-drop")
    }

    @Test(arguments: [CGFloat(300), 520])
    func settingsNavigationKeepsTheWindowSizeWhenSwitchingPages(height: CGFloat) throws {
        _ = NSApplication.shared
        let home = settingsHome()
        let model = AccountSettings(file: home.file, home: home.dir.path) { _ in }
        model.reload()
        let navigation = SettingsNavigation()
        let view = SettingsView(
            model: model,
            notifications: notifications(on: false),
            maxHeight: height,
            defaults: defaults,
            navigation: navigation
        )
        let window = SettingsWindow.makeWindow(view)
        let size = window.frame.size
        #expect(size.height == height)
        for section in SettingsSection.allCases {
            navigation.section = section
            let layout = height < 520 ? "short" : "full"
            try Snapshot.render(window: window, name: "settings-\(layout)-\(section)")
            #expect(window.frame.size == size)
        }
    }
}
