import Combine
import SwiftUI
import ServiceManagement

// Painel da barra de menu: aparece quando nem o notch nem o painel flutuante estão visíveis.
// É o próprio conteúdo do notch expandido (linhas, Melhor agora, ritmo, chips, botões de ícone) sobre o mesmo preto,
// nunca uma segunda versão; fica escuro mesmo com o sistema no modo claro

struct ContentView: View {
    @ObservedObject var store: Store
    @State private var selectedSection: QuotaPanelSection?
    let launchAtLogin: Bool
    let defaults: UserDefaults
    let beforeOpeningWindow: () -> Void
    let activityHost: ActivityHost?
    @AppStorage private var appearance: NotchAppearance
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// Login e defaults entram por fora para os snapshots não lerem o sistema
    init(store: Store,
         launchAtLogin: Bool = SMAppService.mainApp.status == .enabled,
         defaults: UserDefaults = .standard,
         beforeOpeningWindow: @escaping () -> Void = {},
         activityHost: ActivityHost? = nil) {
        self.store = store
        self.activityHost = activityHost
        _appearance = AppStorage(wrappedValue: NotchAppearance.defaultChoice, NotchAppearance.preferenceKey, store: defaults)
        self.launchAtLogin = launchAtLogin
        self.defaults = defaults
        self.beforeOpeningWindow = beforeOpeningWindow
    }

    var body: some View {
        let generation = activityHost.flatMap { store.activityHosts[$0] }
        NotchDetailView(
            store: store,
            openSettings: {
                beforeOpeningWindow()
                SettingsWindow.shared.show(store: store)
            },
            selectedSection: $selectedSection,
            launchAtLogin: launchAtLogin,
            defaults: defaults,
            beforeOpeningWindow: beforeOpeningWindow,
            activityHost: activityHost
        )
        .padding(.top, 8)   // no notch o detalhe começa abaixo da faixa do notch; aqui, abaixo da borda da janela
        .frame(width: Theme.panelWidth)
        .background(Theme.ground)
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)   // pede escura também a moldura do MenuBarExtra, que é do sistema
        .environment(\.usesLiquidGlass, appearance.resolved(
            glassAvailable: NotchAppearance.glassAvailable, reduceTransparency: reduceTransparency
        ) == .liquidGlass)
        .task(id: generation) {
            guard !Task.isCancelled, let generation, let activityHost, store.activityHosts[activityHost] == generation else { return }
            await store.refresh(network: false)
        }
    }

    func scrollable(maxHeight: CGFloat) -> some View {
        ActivityScrollView { self }
            .frame(width: Theme.panelWidth)
            .frame(maxHeight: maxHeight)
            .fixedSize(horizontal: false, vertical: true)
            .background(Theme.ground)
    }
}

/// Usa a janela que hospeda a view para consultar a visibilidade sem alterar o MenuBarExtra.
struct MenuBarContentAnchor: NSViewRepresentable {
    let store: Store

    func makeNSView(context: Context) -> MenuBarVisibilityView {
        let view = MenuBarVisibilityView()
        (QuotaPanel.shared.menuBarContent as? MenuBarVisibilityView)?.onVisibilityChange?(false)
        view.onVisibilityChange = { [weak store, weak view] visible in
            guard let view, QuotaPanel.shared.menuBarContent === view else { return }
            store?.setActivityHost(.menu, visible: visible)
        }
        QuotaPanel.shared.menuBarContent = view
        return view
    }

    func updateNSView(_ nsView: MenuBarVisibilityView, context: Context) {}

    static func dismantleNSView(_ nsView: MenuBarVisibilityView, coordinator: ()) {
        nsView.onVisibilityChange?(false)
        nsView.onVisibilityChange = nil
    }
}

final class MenuBarVisibilityView: NSView {
    var onVisibilityChange: ((Bool) -> Void)?
    private var visibility: [AnyCancellable] = []

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        visibility.removeAll()
        guard let window else { onVisibilityChange?(false); return }
        let center = NotificationCenter.default
        visibility = [
            center.publisher(for: NSWindow.didBecomeKeyNotification, object: window).sink { [weak self] _ in
                self?.reportVisibility()
            },
            center.publisher(for: NSWindow.didResignKeyNotification, object: window).sink { [weak self] _ in
                self?.onVisibilityChange?(false)
            },
            center.publisher(for: NSWindow.willCloseNotification, object: window).sink { [weak self] _ in
                self?.onVisibilityChange?(false)
            },
            center.publisher(for: NSApplication.didHideNotification).sink { [weak self] _ in self?.reportVisibility() },
            center.publisher(for: NSApplication.didUnhideNotification).sink { [weak self] _ in self?.reportVisibility() },
            center.publisher(for: NSWindow.didChangeOcclusionStateNotification, object: window).sink { [weak self] _ in
                self?.reportVisibility()
            },
        ]
        reportVisibility()
    }

    private func reportVisibility() {
        guard let window else { return }
        onVisibilityChange?(window.isKeyWindow && window.activityOnScreen)
    }
}

extension NSWindow {
    var activityOnScreen: Bool {
        isVisible && occlusionState.contains(.visible) && NSApp?.isHidden != true
    }
}
