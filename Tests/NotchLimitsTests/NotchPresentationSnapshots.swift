import Foundation
import SwiftUI
import Testing
@testable import NotchLimits

extension Snapshots {
    @Test func notchAppearanceChoices() throws {
        let model = NotchModel()
        let store = fixtureStore()
        let compact = NotchView(store: store, model: model, openSettings: {}, defaults: defaults)
            .frame(width: 460)
            .fixedSize(horizontal: false, vertical: true)
        try Snapshot.render(compact, backdrop: true, appearance: nil, name: "notch-compact")

        let home = settingsHome()
        let settings = AccountSettings(file: home.file, home: home.dir.path) { _ in }
        let view = SettingsView(model: settings, notifications: notifications(on: false), defaults: defaults, initialSection: .notch)
        let window = SettingsWindow.makeWindow(view)
        try Snapshot.render(window: window, name: "settings-notch-liquid-glass")

        defaults.set(NotchAppearance.classic.rawValue, forKey: NotchAppearance.preferenceKey)
        try Snapshot.render(window: window, name: "settings-notch-classic")
        try Snapshot.render(compact, backdrop: true, appearance: nil, name: "notch-compact-classic")
        try renderNotch(store, name: "notch-panel-classic")
    }

    @Test func refreshedPanelWithNoAccountsAndWithALongAccountName() throws {
        let empty = Store(accounts: [], local: { _ in nil }, autoRefresh: false)
        try renderNotch(empty, name: "notch-quotas-empty")

        let account = Account(
            name: "Claude Projects and Infrastructure Operations",
            glyph: .claude,
            provider: .claude(configDir: "/fixture/.claude")
        )
        let store = Store(accounts: [account], local: { _ in nil }, autoRefresh: false)
        store.usage[account.id] = Usage(
            windows: [window(.session(hours: 5), 89, resetsAt: now + 1_800), window(.weekly, 62, resetsAt: now + 50_000)],
            plan: "max",
            updatedAt: now - 120
        )
        try renderNotch(store, name: "notch-quotas-long-account")
    }

    @Test func fullQuotaValuesFitThePanelAndHistory() throws {
        defaults.set(NotchAppearance.classic.rawValue, forKey: NotchAppearance.preferenceKey)
        let store = fixtureStore(showHistory: true)
        let account = try #require(store.accounts.first)
        let full = Usage(windows: [window(.weekly, 100, resetsAt: now + 86_400)], updatedAt: now)
        store.usage[account.id] = full
        for daysAgo in (0..<7).reversed() {
            let day = now - Double(daysAgo) * 86_400
            var reading = full
            reading.updatedAt = day
            store.history.record(accounts: [account], usage: [account.id: reading], at: day)
        }
        #expect(store.history.days(for: account.id, at: now).map(\.percent) == Array(repeating: 100, count: 7))
        try renderNotch(store, name: "notch-full-quota-history")
    }
}
