import AVFoundation
import SwiftUI
import Testing
@testable import NotchLimits

extension Snapshots {
    @Test func inAppAlertsAndMeetingInPanel() throws {
        let store = fixtureStore()
        let tools = store.protectedTools
        tools.setPresentation(true)
        tools.setInbox(true)
        tools.toggleMeeting(at: now - 125)
        tools.receive(Notice(id: "fixture", title: "Claude Work is close to its limit", body: "5h session: 92%"), kind: .nearLimit)
        try renderNotch(store, name: "protected-notch", section: .tools)
        try renderNotch(store, name: "protected-floating", floating: true, section: .tools)
        let menu = ContentView(store: store, launchAtLogin: true, defaults: defaults)
            .environment(\.initialQuotaPanelSection, .tools)
        try Snapshot.render(menu, backdrop: false, appearance: .aqua, name: "protected-menu-bar")
        try Snapshot.render(window: QuotaPanel.makePanel(menu, maxHeight: 720), name: "protected-keyboard")
    }

    @Test func protectedToolsInSettings() throws {
        let home = settingsHome()
        let model = AccountSettings(file: home.file, home: home.dir.path) { _ in }
        model.reload()
        let tools = ProtectedTools()
        tools.setPresentation(true)
        tools.setInbox(true)
        tools.setSound(.reset, on: true)
        let view = SettingsView(
            model: model,
            notifications: notifications(on: false),
            maxHeight: 970,
            defaults: defaults,
            protectedTools: tools,
            initialSection: .tools
        )
        try Snapshot.render(window: SettingsWindow.makeWindow(view), name: "protected-settings")
    }

    @Test func cameraWindowPermissionAndDenial() throws {
        for status: AVAuthorizationStatus in [.notDetermined, .denied, .authorized] {
            let camera = ProtectedCamera(authorization: { status }, request: { false }, startCapture: { false }, stopCapture: {})
            let eligible = status == .authorized
            let input = InputMute(read: { eligible ? .init(device: 1, muted: true, canSet: true) : nil }, write: { _, _ in false })
            let view = CameraMicrophoneView(camera: camera, input: input, capture: nil)
            let window = PresentationWindows.makeWindow(.camera, content: view)
            try Snapshot.render(window: window, name: "protected-camera-\(status.rawValue)")
        }
    }

    @Test func teleprompterEditingAndReading() throws {
        let text = """
        Open with the goal for this review.
        Give one short example and leave time for questions.
        """
        let editor = PresentationWindows.makeWindow(.teleprompter, content: TeleprompterView(text: text))
        try Snapshot.render(window: editor, name: "protected-teleprompter-editor")
        let script = TeleprompterScript(text)
        let reader = PresentationWindows.makeWindow(.teleprompter, content: TeleprompterView(text: text, script: script))
        try Snapshot.render(window: reader, name: "protected-teleprompter-reading")
    }
}
