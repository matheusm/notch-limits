import SwiftUI
import Testing
@testable import NotchLimits

extension Snapshots {
    @Test func textToolsInEveryPanelAndSettings() throws {
        defaults.set(true, forKey: TextToolsSection.preferenceKey)
        let store = fixtureStore()
        let menu = ContentView(store: store, launchAtLogin: false, defaults: defaults)
            .environment(\.initialQuotaPanelSection, .clipboard)
        try renderNotch(store, name: "text-tools-notch", section: .clipboard)
        try renderNotch(store, name: "text-tools-floating", floating: true, section: .clipboard)
        try Snapshot.render(menu, backdrop: false, appearance: .darkAqua, name: "text-tools-menu")
        try Snapshot.render(window: QuotaPanel.makePanel(menu, maxHeight: 720), name: "text-tools-keyboard")
        let home = settingsHome()
        let settings = AccountSettings(file: home.file, home: home.dir.path) { _ in }
        settings.reload()
        try renderSettings(settings, notifications: notifications(on: false), name: "text-tools-settings", section: .clipboard)
    }

    @Test(arguments: [false, true])
    func textToolsWorkspace(modelAvailable: Bool) throws {
        let speech = TextSpeechFixture(access: modelAvailable ? .authorized : .needsPermission)
        let model = TextToolsSession(
            rewriteAvailable: { modelAvailable },
            speech: speech.client,
            preferredLocale: "en_US"
        )
        if modelAvailable {
            model.source = "I just wanted to check whether we'll have time to review the release notes before the demo on Friday."
            model.result = "Can we review the release notes before Friday’s demo?"
            model.startDictation()
            speech.send(.transcript("Include the links to the updated guide.", final: false))
        }
        let name = modelAvailable ? "text-tools-listening" : "text-tools-unavailable"
        try Snapshot.render(window: TextToolsWindow.makeWindow(model), name: name)
        model.interruptDictation()
    }
}
