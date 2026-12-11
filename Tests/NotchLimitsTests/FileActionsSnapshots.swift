import Foundation
import Testing
@testable import NotchLimits

extension Snapshots {
    @Test func fileActionsPanelAndSettings() throws {
        defaults.set(true, forKey: FileActions.preferenceKey)
        let store = fixtureStore()
        try renderNotch(store, name: "notch-file-actions", section: .clipboard)
        try renderNotch(store, name: "floating-file-actions", floating: true, section: .clipboard)
        let menu = ContentView(store: store, launchAtLogin: true, defaults: defaults)
            .environment(\.initialQuotaPanelSection, .clipboard)
        try Snapshot.render(menu, backdrop: false, appearance: .aqua, name: "menu-bar-file-actions")
        try Snapshot.render(window: QuotaPanel.makePanel(menu, maxHeight: 720), name: "keyboard-file-actions")
        let home = settingsHome()
        let model = AccountSettings(file: home.file, home: home.dir.path) { _ in }
        model.reload()
        try renderSettings(model, notifications: notifications(on: false), name: "settings-file-actions", section: .clipboard)
    }

    @Test func fileActionsWindowTextAndFileStates() throws {
        let shelf = FileShelf()
        try Snapshot.render(window: FileActionsWindow.makeWindow(FileActionsView(shelf: shelf)), name: "file-actions-text")
        let folder = TempDir()
        shelf.add([
            URL(fileURLWithPath: folder.write("Release notes.pdf", "fixture")),
            URL(fileURLWithPath: folder.write("Appendix with a particularly long filename.pdf", "fixture")),
        ])
        try Snapshot.render(
            window: FileActionsWindow.makeWindow(FileActionsView(shelf: shelf, initialAction: .mergePDF)),
            name: "file-actions-files"
        )
        try Snapshot.render(
            window: FileActionsWindow.makeWindow(FileActionsView(shelf: shelf, initialAction: .videoGIF)),
            name: "file-actions-video-gif"
        )
    }

    @Test func fileActionsCaptureStates() throws {
        let shelf = FileShelf()
        let states: [(FileAction, FileActionsCaptureSession.Phase, String)] = [
            (.capture, .idle, "region"),
            (.recordScreen, .idle, "recording-ready"),
            (.recordScreen, .recording, "recording-active"),
            (.scrollCapture, .idle, "scroll-ready"),
            (.scrollCapture, .scrolling(3), "scroll-active"),
        ]
        for (action, phase, name) in states {
            let capture = FileActionsCaptureSession(phase: phase, authorized: phase != .idle)
            let view = FileActionsView(shelf: shelf, initialAction: action, capture: capture)
            try Snapshot.render(window: FileActionsWindow.makeWindow(view), name: "file-actions-\(name)")
        }
    }
}
