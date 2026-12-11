import Combine
import SwiftUI

@MainActor
struct FileActionsSettings: View {
    private let defaults: UserDefaults
    @AppStorage private var enabled: Bool

    init(defaults: UserDefaults) {
        self.defaults = defaults
        _enabled = AppStorage(wrappedValue: false, FileActions.preferenceKey, store: defaults)
    }

    var body: some View {
        SettingsSwitch(title: tr("Show file actions", "Mostrar ações de arquivo", "Mostrar acciones de archivo"), isOn: enabled) {
            enabled.toggle()
            if !enabled {
                FileActionsWindow.shared.close()
                if defaults == .standard { ProtectedTools.shared.invalidateInboxEvents(kind: .download) }
            }
        }
    }
}

@MainActor
struct FileActionsSection: View {
    @AppStorage private var enabled: Bool
    let shelf: FileShelf
    let beforeOpening: () -> Void

    init(shelf: FileShelf, defaults: UserDefaults, beforeOpening: @escaping () -> Void) {
        _enabled = AppStorage(wrappedValue: false, FileActions.preferenceKey, store: defaults)
        self.shelf = shelf
        self.beforeOpening = beforeOpening
    }

    var body: some View {
        if enabled {
            Separator()
            HStack {
                Tag(FileActions.title)
                Spacer()
                IconButton("arrow.up.right.square", label: tr("Open file actions", "Abrir ações de arquivo", "Abrir acciones de archivo")) {
                    beforeOpening()
                    FileActionsWindow.shared.show(shelf: shelf)
                }
            }
            .padding(.vertical, 8)
        }
    }
}

@MainActor
final class FileActionsWindow: NSObject, NSWindowDelegate {
    static let shared = FileActionsWindow()
    private var window: NSWindow?
    private var captureVisibility: AnyCancellable?
    private let capture = FileActionsCaptureSession()

    func show(shelf: FileShelf) {
        QuotaPanel.shared.dismiss()
        let window = window ?? Self.makeWindow(FileActionsView(shelf: shelf, capture: capture))
        if self.window == nil {
            window.center()
            captureVisibility = capture.$phase.map(\.keepsControlsVisible).removeDuplicates().sink { [weak window] pinned in
                window?.level = pinned ? .floating : .normal
                window?.collectionBehavior = pinned ? [.canJoinAllSpaces, .fullScreenAuxiliary] : []
            }
        }
        self.window = window
        window.delegate = self
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func close() { window?.close() }

    func windowWillClose(_ notification: Notification) {
        capture.cancel()
        captureVisibility = nil
        window = nil
    }

    static func makeWindow(_ view: FileActionsView) -> NSWindow {
        let host = NSHostingController(rootView: view)
        let window = NSWindow(contentViewController: host)
        window.styleMask = [.titled, .closable]
        window.title = FileActions.title
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = .black
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        window.setContentSize(host.view.fittingSize)
        return window
    }
}

struct FileActionButton: View {
    let title: String
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Theme.control)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Theme.fillOn, in: Capsule())
                .opacity(enabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
    }
}
