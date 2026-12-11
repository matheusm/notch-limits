import SwiftUI

enum PresentationWindowKind: CaseIterable {
    case camera, teleprompter

    var title: String {
        switch self {
        case .camera: tr("Camera and microphone", "Câmera e microfone", "Cámara y micrófono")
        case .teleprompter: tr("Teleprompter", "Teleprompter", "Teleprónter")
        }
    }
}

@MainActor
final class PresentationWindows: NSObject, NSWindowDelegate {
    static let shared = PresentationWindows()
    private var windows: [PresentationWindowKind: NSWindow] = [:]
    private var camera: ProtectedCamera?

    func show(_ kind: PresentationWindowKind) {
        QuotaPanel.shared.dismiss()
        let window = windows[kind] ?? makeWindow(kind)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func close() {
        for window in Array(windows.values) { window.close() }
    }

    func windowDidResignKey(_ notification: Notification) {
        guard notification.object as? NSWindow === windows[.camera] else { return }
        camera?.setFocused(false)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        guard notification.object as? NSWindow === windows[.camera] else { return }
        camera?.setFocused(true)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              let kind = windows.first(where: { $0.value === window })?.key else { return }
        if kind == .camera {
            camera?.close()
            camera = nil
        }
        windows.removeValue(forKey: kind)
    }

    private func makeWindow(_ kind: PresentationWindowKind) -> NSWindow {
        let window: NSWindow
        switch kind {
        case .camera:
            let capture = CameraCapture()
            let model = capture.model()
            camera = model
            window = Self.makeWindow(
                kind,
                content: CameraMicrophoneView(camera: model, input: .live, capture: capture)
            )
        case .teleprompter:
            window = Self.makeWindow(kind, content: TeleprompterView())
        }
        window.delegate = self
        window.center()
        windows[kind] = window
        return window
    }

    static func makeWindow(_ kind: PresentationWindowKind, content: some View) -> NSWindow {
        let host = NSHostingController(rootView: content
            .padding(20)
            .frame(width: Theme.panelWidth)
            .background(Theme.ground)
            .foregroundStyle(.white)
            .environment(\.colorScheme, .dark))
        let window = NSWindow(contentViewController: host)
        window.title = kind.title
        window.styleMask = [.titled, .closable]
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = .black
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        if kind == .teleprompter { window.level = .floating }
        window.setContentSize(host.view.fittingSize)
        return window
    }
}
