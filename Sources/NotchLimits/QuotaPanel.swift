import Carbon
import Combine
import SwiftUI

@MainActor
final class QuotaPanel {
    static let shared = QuotaPanel()
    private(set) var panel: NSPanel?
    private var visibilityObservers: [AnyCancellable] = []
    private let isOnScreen: @MainActor (NSWindow) -> Bool
    weak var menuBarContent: NSView?

    init(isOnScreen: @escaping @MainActor (NSWindow) -> Bool = { $0.activityOnScreen }) {
        self.isOnScreen = isOnScreen
    }

    var isVisible: Bool { panel.map(isPresented) == true }

    func toggle(store: Store, collapseNotch: () -> Void) {
        guard store.activitySessionActive else { return }
        Self.toggle(
            isOpen: isVisible,
            menuBarOpen: menuBarContent?.window?.isVisible == true,
            close: dismiss,
            collapseNotch: collapseNotch,
            open: { show(store: store) }
        )
    }

    static func toggle(isOpen: Bool, menuBarOpen: Bool, close: () -> Void, collapseNotch: () -> Void, open: () -> Void) {
        if isOpen {
            close()
        } else if !menuBarOpen {
            collapseNotch()
            open()
        }
    }

    func dismiss() {
        panel?.orderOut(nil)
    }

    func openFromSettings(store: Store, collapseNotch: () -> Void) {
        guard store.activitySessionActive else { return }
        Self.openFromSettings(isOpen: isVisible, collapseNotch: collapseNotch) { show(store: store) }
    }

    static func openFromSettings(isOpen: Bool, collapseNotch: () -> Void, open: () -> Void) {
        guard !isOpen else { return }
        collapseNotch()
        open()
    }

    private func show(store: Store) {
        guard let frame = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame else { return }
        let view = ContentView(store: store, beforeOpeningWindow: { [weak self] in self?.dismiss() }, activityHost: .keyboard)
        let panel = Self.makePanel(view, maxHeight: frame.height - 40)
        panel.setFrameOrigin(NSPoint(x: frame.midX - panel.frame.width / 2, y: frame.midY - panel.frame.height / 2))
        self.panel?.orderOut(nil)
        self.panel = panel
        panel.onHide = { [weak self, weak store, weak panel] in
            guard let self, let panel, self.panel === panel else { return }
            visibilityObservers.removeAll()
            self.panel = nil
            store?.setActivityHost(.keyboard, visible: false)
        }
        let reportVisibility = { [weak self, weak store, weak panel] in
            guard let self, let panel, self.panel === panel else { return }
            store?.setActivityHost(.keyboard, visible: isPresented(panel))
        }
        observeVisibility(of: panel, report: reportVisibility)
        panel.makeKeyAndOrderFront(nil)
        reportVisibility()
    }

    private func isPresented(_ panel: NSWindow) -> Bool {
        guard panel.isVisible, !panel.isMiniaturized, isOnScreen(panel) else { return false }
        return NSScreen.screens.contains { screen in
            let overlap = screen.frame.intersection(panel.frame)
            return !overlap.isEmpty
        }
    }

    private func observeVisibility(of panel: KeyboardQuotaPanel, report: @escaping () -> Void) {
        let center = NotificationCenter.default
        let windowChanges = [
            NSWindow.didMoveNotification, NSWindow.didResizeNotification, NSWindow.didChangeScreenNotification,
            NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification,
        ]
        visibilityObservers = windowChanges.map { name in
            center.publisher(for: name, object: panel).sink { _ in report() }
        }
        visibilityObservers += [
            NSApplication.didHideNotification, NSApplication.didUnhideNotification, NSApplication.didChangeScreenParametersNotification,
        ].map { name in
            center.publisher(for: name).sink { _ in report() }
        }
        visibilityObservers.append(center.publisher(for: NSWindow.willCloseNotification, object: panel).sink { [weak panel] _ in
            panel?.onHide?()
        })
    }

    static func makePanel(_ view: some View, maxHeight: CGFloat) -> KeyboardQuotaPanel {
        let root = ActivityScrollView { view }
            .frame(width: Theme.panelWidth)
            .frame(maxHeight: maxHeight)
            .fixedSize(horizontal: false, vertical: true)
            .background(Theme.ground)
            .clipShape(.rect(cornerRadius: 14))
        let host = NSHostingView(rootView: root)
        let panel = KeyboardQuotaPanel(
            contentRect: NSRect(origin: .zero, size: host.fittingSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = tr("Quota", "Cotas", "Cuotas")
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.contentView = host
        return panel
    }
}

final class KeyboardQuotaPanel: NSPanel {
    var onHide: (() -> Void)?

    override func orderOut(_ sender: Any?) {
        super.orderOut(sender)
        onHide?()
    }

    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, isKeyWindow, event.keyCode == UInt16(kVK_Escape) {
            orderOut(nil)
        } else {
            super.sendEvent(event)
        }
    }

    override func resignKey() {
        super.resignKey()
        // Sai da pilha depois que o AppKit conclui a troca de foco.
        Task { @MainActor [weak self] in
            if let self, !isKeyWindow { orderOut(nil) }
        }
    }
}
