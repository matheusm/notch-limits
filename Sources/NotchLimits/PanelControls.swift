import SwiftUI

enum PanelOpening: String, CaseIterable {
    case hover, click, doubleClick

    static let preferenceKey = "panelOpening"
    static let displayKey = "panelDisplayUUID"

    var label: String {
        switch self {
        case .hover: tr("Hover", "Passar o mouse", "Pasar el cursor")
        case .click: tr("Click", "Clique", "Clic")
        case .doubleClick: tr("Double-click", "Clique duplo", "Doble clic")
        }
    }
}

final class NotchHostingView<Content: View>: NSHostingView<Content> {
    // O painel não ativa o app, então o primeiro clique precisa chegar ao conteúdo.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

extension NSScreen {
    var panelDisplayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    var panelDisplayUUID: String? {
        guard let id = panelDisplayID, let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }
}

struct PanelHeaderOpening: ViewModifier {
    let opening: PanelOpening
    let expanded: Bool
    let toggle: () -> Void
    var value = ""

    private var label: String {
        expanded ? tr("Close quota panel", "Fechar painel de cotas", "Cerrar panel de cuotas")
            : tr("Open quota panel", "Abrir painel de cotas", "Abrir panel de cuotas")
    }

    func body(content: Content) -> some View {
        switch opening {
        case .hover:
            content.accessibilityElement(children: .ignore).accessibilityLabel(value)
        case .click:
            Button(action: toggle) { content.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityLabel(label)
                .accessibilityValue(value)
                .help(label)
        case .doubleClick:
            content.contentShape(Rectangle())
                .onTapGesture(count: 2, perform: toggle)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(label)
                .accessibilityValue(value)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(.default) { toggle() }
                .help("\(opening.label) · \(label)")
        }
    }
}

struct PanelControlsSettings: View {
    @AppStorage private var opening: PanelOpening
    @AppStorage private var display: String
    @AppStorage private var showFloating: Bool
    @AppStorage private var slowHover: Bool
    @State private var chooseDisplay = false
    private let displays: () -> [Display]

    struct Display: Identifiable {
        let id: String
        let name: String
    }

    init(
        defaults: UserDefaults,
        displays: @escaping () -> [Display] = Self.connectedDisplays,
        showDisplayChoices: Bool = false
    ) {
        _opening = AppStorage(wrappedValue: .hover, PanelOpening.preferenceKey, store: defaults)
        _display = AppStorage(wrappedValue: "", PanelOpening.displayKey, store: defaults)
        _showFloating = AppStorage(wrappedValue: false, showFloatingQuotaPanelKey, store: defaults)
        _slowHover = AppStorage(wrappedValue: false, slowNotchHoverKey, store: defaults)
        _chooseDisplay = State(initialValue: showDisplayChoices)
        self.displays = displays
    }

    var body: some View {
        Group {
            HStack(spacing: 6) {
                ForEach(PanelOpening.allCases, id: \.self) { mode in
                    Chip(mode.label, on: opening == mode) { opening = mode }
                }
            }
            if opening == .hover {
                Chip(tr("Open notch more slowly", "Abrir o notch mais devagar", "Abrir el notch más despacio"), on: slowHover) {
                    slowHover.toggle()
                }
            }
            Chip(
                tr("Float on displays without a notch", "Flutuar em telas sem notch", "Flotar en pantallas sin notch"),
                on: showFloating
            ) { showFloating.toggle() }
            Chip(tr("Choose display", "Escolher tela", "Elegir pantalla"), on: chooseDisplay) { chooseDisplay.toggle() }
            if chooseDisplay { displayChoices }
        }
    }

    private var displayChoices: some View {
        let connected = displays()
        return VStack(alignment: .leading, spacing: 5) {
            Chip(tr("Automatic", "Automático", "Automático"), on: display.isEmpty) { display = "" }
            ForEach(connected) { screen in
                Chip(screen.name, on: screen.id == display) { display = screen.id }
            }
            if !display.isEmpty && !connected.contains(where: { $0.id == display }) {
                Text(tr("Preferred display disconnected", "Tela preferida desconectada", "Pantalla preferida desconectada"))
                    .secondaryText()
            }
        }
        .padding(.leading, 12)
    }

    private static func connectedDisplays() -> [Display] {
        NSScreen.screens.compactMap { screen in
            screen.panelDisplayUUID.map { Display(id: $0, name: screen.localizedName) }
        }
    }
}

/// Quando o notch expande e recolhe. Puro (o ponteiro e o relógio entram por fora) para os testes;
/// o NotchController só mede a área e aplica o resultado
struct HoverState {
    static let openDelay: TimeInterval = 0.15    // não abre quando o mouse só passa a caminho do menu
    static let slowOpenDelay: TimeInterval = 0.6
    static let closeDelay: TimeInterval = 0.3
    private(set) var expanded = false
    private var insideSince: Date?
    private var outsideSince: Date?
    private var awaitingMotion = false
    private var heldClosed = false               // recolhido ao abrir uma janela: espera o ponteiro sair

    /// Um passo do timer; inside = o ponteiro está na área atual (painel expandido, ou notch e orelhas)
    mutating func update(inside: Bool, now: Date, slowHover: Bool = false, clickOnly: Bool = false, pointerMoved: Bool = true) {
        if pointerMoved { awaitingMotion = false }
        guard !awaitingMotion else { return }
        if inside {
            outsideSince = nil
            guard !expanded, !heldClosed, !clickOnly else { return }
            let since = insideSince ?? now
            insideSince = since
            let delay = slowHover ? Self.slowOpenDelay : Self.openDelay
            if now.timeIntervalSince(since) > delay { set(true) }
        } else {
            insideSince = nil
            heldClosed = false
            guard expanded else { return }
            let since = outsideSince ?? now
            outsideSince = since
            if now.timeIntervalSince(since) > Self.closeDelay { set(false) }
        }
    }

    /// Abrir uma janela recolhe na hora, para ela não ficar sob o painel; só expande de novo quando o ponteiro
    /// sair da área e voltar
    mutating func dismiss() {
        set(false)
        heldClosed = true
        awaitingMotion = true
    }

    mutating func geometryChanged() {
        guard !expanded else { return }
        insideSince = nil
        awaitingMotion = true
    }

    /// Sem tela com notch (ou notch desligado): recolhe sem segurar
    mutating func collapse() { set(false) }

    mutating func click() {
        if !heldClosed { set(!expanded) }
    }

    private mutating func set(_ on: Bool) {
        expanded = on
        insideSince = nil
        outsideSince = nil
    }
}
