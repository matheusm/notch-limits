import SwiftUI

struct TextToolsSection: View {
    static let title = tr("Text tools", "Ferramentas de texto", "Herramientas de texto")
    static let preferenceKey = "showTextTools"

    @AppStorage private var enabled: Bool
    let beforeOpening: () -> Void

    init(defaults: UserDefaults, beforeOpening: @escaping () -> Void) {
        _enabled = AppStorage(wrappedValue: false, Self.preferenceKey, store: defaults)
        self.beforeOpening = beforeOpening
    }

    var body: some View {
        if enabled {
            Separator()
            HStack {
                Tag(Self.title)
                Spacer()
                let label = tr("Open text tools", "Abrir ferramentas de texto", "Abrir herramientas de texto")
                IconButton("arrow.up.right.square", label: label) {
                    beforeOpening()
                    TextToolsWindow.shared.show()
                }
            }
            .padding(.vertical, 8)
        }
    }
}

struct TextToolsSettings: View {
    @AppStorage private var enabled: Bool

    init(defaults: UserDefaults) {
        _enabled = AppStorage(wrappedValue: false, TextToolsSection.preferenceKey, store: defaults)
    }

    var body: some View {
        Chip(TextToolsSection.title, on: enabled) {
            enabled.toggle()
            if !enabled { TextToolsWindow.shared.close() }
        }
    }
}

@MainActor
final class TextToolsWindow: NSObject, NSWindowDelegate {
    static let shared = TextToolsWindow()
    private var window: NSWindow?
    private var session: TextToolsSession?

    func show() {
        QuotaPanel.shared.dismiss()
        if window == nil {
            let session = TextToolsSession(speech: .system())
            let maxHeight = (NSScreen.main?.visibleFrame.height ?? 800) - 80
            let window = Self.makeWindow(session, height: min(Self.workspaceHeight, maxHeight))
            window.delegate = self
            window.center()
            self.session = session
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func close() { window?.close() }

    func windowDidBecomeKey(_ notification: Notification) { session?.refreshAvailability() }

    func windowDidResignKey(_ notification: Notification) { session?.interruptDictation() }

    func windowWillClose(_ notification: Notification) {
        session?.close()
        session = nil
        window = nil
    }

    nonisolated private static let workspaceHeight: CGFloat = 470

    static func makeWindow(_ session: TextToolsSession, height: CGFloat = workspaceHeight) -> NSWindow {
        SettingsWindow.makeWindow(
            TextToolsView(model: session)
                .frame(width: 510, height: height)
                .background(Theme.ground)
                .foregroundStyle(.white)
                .environment(\.colorScheme, .dark),
            title: TextToolsSection.title
        )
    }
}
