import SwiftUI
import ServiceManagement
// "Orelhas" com os anéis, coladas no notch; o painel expande para baixo

private let earWidth: CGFloat = 56
private let expandedWidth = Theme.panelWidth
private let floatingHeight: CGFloat = 32
private let ringSize: CGFloat = 16
private let ringSpacing: CGFloat = 5
private let notchAnimationDuration = 0.22

private func floatingPillWidth(accountCount: Int) -> CGFloat {
    let rings = CGFloat(accountCount) * (ringSize * 9 / 8)
    let gaps = CGFloat(max(0, accountCount - 1)) * ringSpacing
    return max(44, rings + gaps + 24)
}
// metade das contas de cada lado do notch (a sobra vai pra esquerda)
private func leftAccounts(_ list: [Account]) -> ArraySlice<Account> { list.prefix((list.count + 1) / 2) }
private func rightAccounts(_ list: [Account]) -> ArraySlice<Account> { list.dropFirst((list.count + 1) / 2) }

/// Chave do chip "Notch" (UserDefaults): ausente = mostrar o notch
let showNotchKey = "showNotch"
let slowNotchHoverKey = "slowNotchHover"
let showFloatingQuotaPanelKey = "showFloatingQuotaPanel"

/// Estado compartilhado com a barra de menu: esconde o ícone enquanto o painel flutuante ou o notch aparece
@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()
    @Published var quotaPanelVisible = false
    @Published var sessionActive = false
}

@MainActor
final class NotchModel: ObservableObject {
    @Published var surfaceVisible = true
    static let maximumHeight: CGFloat = 720
    @Published var expanded = false {
        didSet { if oldValue != expanded { motionRevision = UUID() } }
    }
    private(set) var motionRevision = UUID()
    @Published var selectedSection: QuotaPanelSection?
    @Published var notchSize = CGSize(width: 185, height: 32)
    @Published var floating = false
    @Published var panelHeight = maximumHeight
    @Published var opening = PanelOpening.hover
    var animatesMotion = true
    var contentHeight: CGFloat = 0
    var headerHeight: CGFloat { headerHeight(expanded: expanded) }

    func headerHeight(expanded: Bool) -> CGFloat {
        guard floating else { return notchSize.height }
        return expanded ? 10 : floatingHeight
    }

    func collapsedWidth(accountCount: Int, mode: NotchHeaderMode) -> CGFloat {
        guard floating else { return notchSize.width + earWidth * 2 }
        return mode == .rings ? min(floatingPillWidth(accountCount: accountCount), expandedWidth) : earWidth * 2
    }

    func windowFrame(topCenter: CGPoint, accountCount: Int, mode: NotchHeaderMode, reservesExpandedSpace: Bool) -> CGRect {
        let width = reservesExpandedSpace ? expandedWidth + 80 : collapsedWidth(accountCount: accountCount, mode: mode)
        let height = reservesExpandedSpace ? panelHeight : headerHeight
        return CGRect(x: topCenter.x - width / 2, y: topCenter.y - height, width: width, height: height)
    }
}

struct NotchView: View {
    @ObservedObject var store: Store
    @ObservedObject var model: NotchModel
    @AppStorage private var appearance: NotchAppearance
    /// Engrenagem: o controller recolhe o notch antes de abrir os Ajustes, para a janela não ficar sob o painel
    let openSettings: () -> Void
    /// Lidos a cada expansão; os snapshots injetam os seus
    let launchAtLogin: () -> Bool
    let defaults: UserDefaults
    let beforeOpeningWindow: () -> Void
    let togglePanel: () -> Void
    let onMotionEnd: (Bool, UUID) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var showsDetails: Bool?
    @State private var progress: CGFloat?

    init(store: Store,
         model: NotchModel,
         openSettings: @escaping () -> Void,
         launchAtLogin: @escaping () -> Bool = { SMAppService.mainApp.status == .enabled },
         defaults: UserDefaults = .standard,
         beforeOpeningWindow: @escaping () -> Void = {},
         togglePanel: @escaping () -> Void = {},
         onMotionEnd: @escaping (Bool, UUID) -> Void = { _, _ in }) {
        self.store = store
        self.model = model
        _appearance = AppStorage(wrappedValue: NotchAppearance.defaultChoice, NotchAppearance.preferenceKey, store: defaults)
        self.openSettings = openSettings
        self.launchAtLogin = launchAtLogin
        self.defaults = defaults
        self.beforeOpeningWindow = beforeOpeningWindow
        self.togglePanel = togglePanel
        self.onMotionEnd = onMotionEnd
    }

    var body: some View {
        let summary = store.activities
        let width = model.collapsedWidth(accountCount: summary.accountCount, mode: summary.mode)
        let resolved = appearance.resolved(glassAvailable: NotchAppearance.glassAvailable, reduceTransparency: reduceTransparency)
        let reveal = progress ?? (model.expanded ? 1 : 0)
        let silhouette = NotchSilhouette(
            compact: CGSize(width: width, height: model.headerHeight(expanded: false)),
            expandedWidth: expandedWidth,
            floating: model.floating,
            progress: reveal
        )
        ZStack(alignment: .top) {
            if showsDetails ?? model.expanded {
                expandedPanel
                    .modifier(NotchMotionContent(progress: reveal, expanded: true))
                    .allowsHitTesting(model.expanded)
                    .accessibilityHidden(!model.expanded)
            }
            collapsedHeader(summary, width: width)
                .modifier(NotchMotionContent(progress: reveal, expanded: false))
                .allowsHitTesting(!model.expanded)
                .accessibilityHidden(model.expanded)
        }
        .clipShape(silhouette)
        .background { NotchBackdrop(shape: silhouette, appearance: resolved).allowsHitTesting(false) }
        .environment(\.usesLiquidGlass, resolved == .liquidGlass)
        .environment(\.colorScheme, .dark)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: model.motionRevision, initial: true) { _, _ in
            let expanded = model.expanded
            if showsDetails == nil {
                showsDetails = expanded
                progress = expanded ? 1 : 0
            } else if expanded && showsDetails == false {
                showsDetails = true
            } else {
                animate(expanded)
            }
        }
    }

    private var expandedPanel: some View {
        VStack(spacing: 0) {
            openingHeader(Color.clear, width: expandedWidth, expanded: true)
            ActivityScrollView { detail }
            .frame(maxHeight: model.panelHeight - model.headerHeight(expanded: true))
            .fixedSize(horizontal: false, vertical: true)
            .background(GeometryReader { geo in
                Color.clear.onAppear {
                    model.contentHeight = geo.size.height
                    if model.expanded && progress == 0 { animate(true) }
                }
                    .onChange(of: geo.size.height) { _, height in model.contentHeight = height }
            })
        }
        .frame(width: expandedWidth)
    }

    var detail: NotchDetailView {
        NotchDetailView(
            store: store,
            openSettings: openSettings,
            selectedSection: $model.selectedSection,
            launchAtLogin: launchAtLogin(),
            defaults: defaults,
            showsNotchToggle: !model.floating,
            beforeOpeningWindow: beforeOpeningWindow,
            activityHost: .notch
        )
    }

    private func animate(_ expanded: Bool) {
        let revision = model.motionRevision
        let animation: Animation? = reduceMotion || !model.animatesMotion ? nil : .easeInOut(duration: notchAnimationDuration)
        withAnimation(animation, completionCriteria: .removed) {
            progress = expanded ? 1 : 0
        } completion: {
            guard model.motionRevision == revision, model.expanded == expanded else { return }
            if !expanded { showsDetails = false }
            onMotionEnd(expanded, revision)
        }
    }

    private func openingHeader(_ content: some View, width: CGFloat, expanded: Bool) -> some View {
        content.frame(width: width, height: model.headerHeight(expanded: expanded))
            .modifier(PanelHeaderOpening(opening: model.opening, expanded: expanded, toggle: togglePanel))
    }

    @ViewBuilder
    private func collapsedHeader(_ summary: LiveActivityProjection, width: CGFloat) -> some View {
        switch model.headerUpdates(for: summary) {
        case .seconds:
            TimelineView(.animation(minimumInterval: 1)) { context in
                compactControl(summary, width: width, date: context.date)
            }
        case .minutes:
            TimelineView(.everyMinute) { context in compactControl(summary, width: width, date: context.date) }
        case .static:
            compactControl(summary, width: width, date: Date())
        }
    }

    private func compactControl(_ summary: LiveActivityProjection, width: CGFloat, date: Date) -> some View {
        compactHeader(width: width, summary: summary, date: date)
            .frame(width: width, height: model.headerHeight(expanded: false))
            .overlay(alignment: .topTrailing) {
                if summary.hasIndicator { ActivityIndicator().padding(.top, 4).padding(.trailing, 6) }
            }
            .modifier(PanelHeaderOpening(
                opening: model.opening,
                expanded: false,
                toggle: togglePanel,
                value: store.activityHeaderValue(summary, date: date)
            ))
    }

    @ViewBuilder
    private func compactHeader(width: CGFloat, summary: LiveActivityProjection, date: Date) -> some View {
        if summary.mode == .rings {
            compactRings(width: width)
        } else {
            HStack(spacing: 0) {
                CompactQuotaBadge(peak: store.accounts.compactMap { store.usage[$0.id]?.peak }.max())
                    .frame(width: earWidth)
                if !model.floating { Color.clear.frame(width: model.notchSize.width) }
                activityBadge(summary, date: date).frame(width: earWidth)
            }
        }
    }

    @ViewBuilder
    private func activityBadge(_ summary: LiveActivityProjection, date: Date) -> some View {
        switch summary.mode {
        case .focus:
            if let focus = summary.focus {
                let symbol = focus.activity == .stopwatch ? "stopwatch" : focus.activity == .countdown ? "hourglass" : "timer"
                Label(focus.compactTime, systemImage: focus.isPaused ? "pause.fill" : symbol)
                    .font(Theme.control.weight(.semibold).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.75)
            }
        case .meeting:
            if let meeting = summary.meeting { Image(systemName: meeting.phase.symbol).font(Theme.body).accessibilityHidden(true) }
        case .music:
            if let track = summary.track {
                Label(track.title, systemImage: "play.fill").font(Theme.icon).lineLimit(1).padding(.horizontal, 3)
            }
        case .clock:
            Text(notchClockTime(date)).font(Theme.body.weight(.semibold).monospacedDigit())
        case .rings: EmptyView()
        }
    }

    @ViewBuilder
    private func compactRings(width: CGFloat) -> some View {
        if model.floating {
            let naturalWidth = floatingPillWidth(accountCount: store.accounts.count)
            rings(store.accounts[...])
                .fixedSize()
                .frame(width: naturalWidth)
                .scaleEffect(width / naturalWidth, anchor: .center)
                .frame(width: width)
        } else {
            HStack(spacing: 0) {
                rings(leftAccounts(store.accounts)).frame(width: earWidth)
                Color.clear.frame(width: model.notchSize.width)
                rings(rightAccounts(store.accounts)).frame(width: earWidth)
            }
        }
    }

    private func rings(_ items: ArraySlice<Account>) -> some View {
        HStack(spacing: ringSpacing) {
            ForEach(Array(items)) { acc in
                let peak = store.usage[acc.id]?.peak
                RingIcon(
                    percent: peak,
                    glyph: acc.glyph,
                    tint: .white,
                    progressTint: peak.flatMap(alertColor(for:)) ?? Theme.ring,
                    size: ringSize
                )
            }
        }
    }
}
