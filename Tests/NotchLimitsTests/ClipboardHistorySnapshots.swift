import Foundation
import Testing
@testable import NotchLimits

extension Snapshots {
    @Test func sidebarFilesAndClipboardShareTheSamePage() throws {
        let board = FakeClipboard()
        let store = fixtureStore(clipboard: board.history(isOn: true))
        let files = TempDir()
        let file = files.write("notes.txt", "Example")
        defaults.set(true, forKey: FileShelf.preferenceKey)
        store.fileShelf.add([URL(fileURLWithPath: file)])
        board.put("Review the weekly reset")
        board.tick?()
        try renderNotch(store, name: "notch-files-and-clipboard", section: .clipboard)
    }

    @Test func emptyClipboardHistory() throws {
        let board = FakeClipboard()
        let store = fixtureStore(clipboard: board.history(isOn: true))
        try renderNotch(store, name: "clipboard-notch-empty", section: .clipboard)
    }

    @Test func populatedClipboardHistory() throws {
        let board = FakeClipboard()
        let store = fixtureStore(clipboard: board.history(isOn: true))
        for text in [
            "Check the weekly reset",
            "Review the keyboard panel before the next release",
            "swift test --filter ClipboardHistoryTests",
            "Draft notes\nShare feedback on Thursday",
        ] {
            board.put(text)
            board.tick?()
        }
        try renderNotch(store, name: "clipboard-notch-populated", section: .clipboard)
        try renderNotch(store, name: "clipboard-floating-panel", floating: true, section: .clipboard)
        let panel = ContentView(store: store, launchAtLogin: true, defaults: defaults)
            .environment(\.initialQuotaPanelSection, .clipboard)
        try Snapshot.render(panel, backdrop: false, appearance: .aqua, name: "clipboard-menu-bar-panel")
        try Snapshot.render(window: QuotaPanel.makePanel(panel, maxHeight: 720), name: "clipboard-keyboard-panel")
    }

    @Test func enabledClipboardSettings() throws {
        let home = settingsHome()
        let model = AccountSettings(file: home.file, home: home.dir.path) { _ in }
        model.reload()
        let view = SettingsView(
            model: model,
            notifications: notifications(on: false),
            maxHeight: 1_250,
            defaults: defaults,
            clipboardHistory: FakeClipboard().history(isOn: true),
            initialSection: .clipboard
        )
        try Snapshot.render(window: SettingsWindow.makeWindow(view), name: "clipboard-settings-on")
    }
}
