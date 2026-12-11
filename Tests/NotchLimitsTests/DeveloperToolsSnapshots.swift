import AppKit
import SwiftUI
import Testing
@testable import NotchLimits

extension Snapshots {
    @Test func developerToolsInNotchAndKeyboardQuotaPanel() async throws {
        defaults.set(true, forKey: DeveloperTools.preferenceKey)
        let home = TempDir()
        home.write("claude/projects/project/session.jsonl", """
        {"type":"assistant","message":{"id":"message","model":"claude-sonnet-4-6",\
        "usage":{"input_tokens":42500,"output_tokens":5300,"cache_read_input_tokens":350}}}
        """)
        home.write("gemini/project/chats/session-1.jsonl", #"{"type":"gemini","id":"m1","tokens":{"total":8260}}"#)
        let account = Account(name: "Claude", glyph: .claude, provider: .claude(configDir: home.path + "/claude"))
        let geminiRoot = URL(fileURLWithPath: home.path + "/gemini")
        let store = fixtureStore()
        await store.developerTools.select(.tokens, accounts: [account], geminiRoot: geminiRoot)
        try renderNotch(store, name: "developer-tokens-notch", section: .tools)
        let content = ContentView(store: store, launchAtLogin: true, defaults: defaults)
            .environment(\.initialQuotaPanelSection, .tools)
        try Snapshot.render(content, backdrop: false, appearance: .aqua, name: "developer-tokens-menu-bar")
        try Snapshot.render(window: QuotaPanel.makePanel(content, maxHeight: 720), name: "developer-tokens-keyboard")

        await store.developerTools.select(.completion, accounts: [])
        try renderNotch(store, name: "developer-completion-notch", section: .tools)
        #expect(store.developerTools.startWatching() != nil)
        defer { store.developerTools.stopWatching() }
        try renderNotch(store, name: "developer-completion-waiting-notch", section: .tools)
    }

    @Test func developerSettingsShowsExplicitBannerActionAndLocalQuotaShortcut() throws {
        defaults.set(true, forKey: DeveloperTools.preferenceKey)
        let home = settingsHome()
        let model = AccountSettings(file: home.file, home: home.dir.path) { _ in }
        model.reload()
        let view = SettingsView(
            model: model,
            notifications: notifications(on: false),
            maxHeight: 1_500,
            defaults: defaults,
            initialSection: .tools
        )
        try Snapshot.render(window: SettingsWindow.makeWindow(view), name: "settings-developer-tools")
    }

    @Test func developerInspectionShowsHomebrewAndListenerRows() throws {
        let packages = [
            DeveloperInspection.Package(name: "jq", isCask: false, prefix: "/opt/homebrew"),
            DeveloperInspection.Package(name: "ghostty", isCask: true, prefix: "/opt/homebrew"),
        ]
        let ports = [
            DeveloperInspection.Listener(endpoint: "127.0.0.1:3000", pid: 420, process: "node"),
            DeveloperInspection.Listener(endpoint: "[::1]:5432", pid: 44, process: "postgres"),
        ]
        let terminals = [
            DeveloperInspection.TerminalProcess(device: "ttys001", pid: 66, process: "zsh"),
            DeveloperInspection.TerminalProcess(device: "ttys001", pid: 75, process: "swift-build"),
        ]
        let view = VStack(alignment: .leading, spacing: 10) {
            DeveloperReadingView(reading: .packages(packages))
            Separator()
            DeveloperReadingView(reading: .ports(ports))
            Separator()
            DeveloperReadingView(reading: .terminal(terminals))
        }
        .padding(20)
        .frame(width: Theme.panelWidth)
        .background(Theme.ground)
        .foregroundStyle(.white)
        try Snapshot.render(view, backdrop: false, appearance: .darkAqua, name: "developer-inspection-rows")
    }
}
