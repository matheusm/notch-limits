import SwiftUI
import ServiceManagement

// MARK: - Detalhe expandido

struct NotchDetailView: View {
    @ObservedObject var store: Store
    let openSettings: () -> Void
    @ObservedObject private var history: QuotaHistory
    @ObservedObject private var focusTimer: FocusTimer
    let showsNotchToggle: Bool
    @State private var launchAtLogin: Bool
    @State private var showFullPanel = false
    @State private var inboxOpen = false
    @State private var destination: ActivityDestination?
    @State private var destinationRequest = UUID()
    @FocusState private var keyboardFocus: ActivityControl?
    @AccessibilityFocusState private var accessibilityFocus: ActivityControl?
    @AppStorage private var mediaEnabled: Bool
    @AppStorage private var mediaSource: CatalogMediaSource
    let activityHost: ActivityHost?
    @Binding var selectedSection: QuotaPanelSection?
    @Environment(\.initialQuotaPanelSection) private var initialSection
    @Environment(\.activityScrollProxy) private var scrollProxy
    @AppStorage private var showNotch: Bool
    @AppStorage private var clockEnabled: Bool
    @AppStorage private var developerToolsEnabled: Bool
    @AppStorage private var fileShelfEnabled: Bool
    private let fileShelf: FileShelfView
    private let clock: NotchClockSection
    private let focusTools: FocusUtilitySection
    private let fileActions: FileActionsSection
    private let workstation: WorkstationSection
    private let textTools: TextToolsSection
    private let media: CatalogMediaSection
    private let systemStatus: SystemStatusSection
    private let beforeOpeningWindow: () -> Void

    /// Login e defaults entram por fora para os snapshots não lerem o sistema
    init(store: Store,
         openSettings: @escaping () -> Void,
         selectedSection: Binding<QuotaPanelSection?>,
         launchAtLogin: Bool = SMAppService.mainApp.status == .enabled,
         defaults: UserDefaults = .standard,
         showsNotchToggle: Bool = true,
         beforeOpeningWindow: @escaping () -> Void = {},
         activityHost: ActivityHost? = nil) {
        self.store = store
        self.activityHost = activityHost
        _mediaEnabled = AppStorage(wrappedValue: false, CatalogMediaSection.preferenceKey, store: defaults)
        _mediaSource = AppStorage(wrappedValue: .music, CatalogMediaSection.sourceKey, store: defaults)
        self.openSettings = openSettings
        _selectedSection = selectedSection
        history = store.history
        focusTimer = store.focusTimer
        self.showsNotchToggle = showsNotchToggle
        _launchAtLogin = State(initialValue: launchAtLogin)
        _showNotch = AppStorage(wrappedValue: true, showNotchKey, store: defaults)
        _clockEnabled = AppStorage(wrappedValue: false, notchClockKey, store: defaults)
        _developerToolsEnabled = AppStorage(wrappedValue: false, DeveloperTools.preferenceKey, store: defaults)
        _fileShelfEnabled = AppStorage(wrappedValue: false, FileShelf.preferenceKey, store: defaults)
        self.beforeOpeningWindow = beforeOpeningWindow
        clock = NotchClockSection(defaults: defaults)
        focusTools = FocusUtilitySection(utility: store.focusUtility) {
            beforeOpeningWindow()
            FocusUtilityWindow.shared.show(utility: store.focusUtility)
        }
        fileShelf = FileShelfView(shelf: store.fileShelf, defaults: defaults, beforeChoosing: beforeOpeningWindow)
        fileActions = FileActionsSection(shelf: store.fileShelf, defaults: defaults, beforeOpening: beforeOpeningWindow)
        workstation = WorkstationSection(defaults: defaults, beforeOpening: beforeOpeningWindow)
        textTools = TextToolsSection(defaults: defaults, beforeOpening: beforeOpeningWindow)
        media = CatalogMediaSection(defaults: defaults, player: store.mediaPlayer, beforeOpening: beforeOpeningWindow)
        systemStatus = SystemStatusSection(defaults: defaults, beforeOpeningWindow: beforeOpeningWindow)
    }

    var body: some View {
        panelContent
            .onChange(of: destinationRequest) { _, _ in
                if let destination { scrollProxy?.scrollTo(destination, anchor: .top) }
            }
            .onChange(of: manualMediaVisible, initial: true) { _, visible in
                if let activityHost { store.setManualMedia(activityHost, visible: visible) }
            }
            .onChange(of: mediaSource) { _, _ in store.readActivityPreferences() }
    }

    private var manualMediaVisible: Bool {
        activityHost.flatMap { store.activityHosts[$0] } != nil && section.wrappedValue == .tools
            && mediaEnabled && mediaSource != .local
    }

    private var panelContent: some View {
        let focusActive = focusTimer.activeInterval != nil
        let focus = ActivityFocus(keyboard: $keyboardFocus, accessibility: $accessibilityFocus)
        let live = LiveActivityDetail(
            store: store,
            player: store.mediaPlayer,
            host: activityHost,
            section: section.wrappedValue,
            focus: focus,
            beforeOpening: beforeOpeningWindow,
            navigate: navigate,
            inboxOpen: $inboxOpen
        )
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                SectionNavigation(selection: section, title: { $0.title }, symbol: { $0.symbol }, activityFocus: focus)
                live.padding(.top, live.hasContent ? 10 : 0)
            }
            switch section.wrappedValue {
            case .quotas: quotas(focusActive: focusActive)
            case .pomodoro: focusSection
            case .clipboard: clipboardSection
            case .tools: toolsSection
            }
            FocusUtilityBreakNotice(utility: store.focusUtility)
            footer
        }
        .padding(.horizontal, 14)
        .padding(.top, 5)
        .padding(.bottom, 12)
        .foregroundStyle(.white)
        .onChange(of: focusActive) { _, _ in showFullPanel = false }
    }

    private func navigate(_ target: ActivityDestination) {
        section.wrappedValue = target.section
        if target.section == .quotas { showFullPanel = true }
        destination = target
        destinationRequest = UUID()
    }

    private var section: Binding<QuotaPanelSection> {
        Binding(get: { selectedSection ?? initialSection }, set: { selectedSection = $0 })
    }

    private func quotas(focusActive: Bool) -> some View {
        let now = Date()
        let best = bestAccountIDs(accounts: store.accounts, usage: store.usage, now: now)
        let compact = focusActive && !showFullPanel
        return VStack(alignment: .leading, spacing: 0) {
            if focusActive {
                FocusTimerSection(timer: focusTimer).padding(.vertical, 8)
                Separator()
            }
            if store.accounts.isEmpty {
                PanelIntro(
                    symbol: "person.crop.circle.badge.plus",
                    title: tr("No accounts found", "Nenhuma conta encontrada", "No se encontraron cuentas"),
                    message: tr("Manage Claude and Codex accounts in Settings.",
                                "Gerencie contas do Claude e Codex nos Ajustes.",
                                "Gestiona las cuentas de Claude y Codex en Ajustes.")
                )
                .padding(.vertical, 12)
            }
            ForEach(store.accounts) { acc in
                NotchAccountRow(
                    account: acc,
                    usage: store.usage[acc.id],
                    isBest: best.contains(acc.id),
                    history: compact ? [] : history.days(for: acc.id, at: now),
                    compact: compact
                )
                .padding(.vertical, compact ? 6 : 11)
                .id(ActivityDestination.quota(acc.id))
                if acc.id != store.accounts.last?.id { Separator() }
            }
            if !compact && clockEnabled { clock }
            if focusActive {
                Chip(tr("Quota details", "Detalhes das cotas", "Detalles de cuotas"), on: showFullPanel) { showFullPanel.toggle() }
                    .padding(.top, 6)
            }
        }
        .padding(.horizontal, 11)
        .padding(.bottom, clockEnabled || focusActive ? 10 : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panelSurface()
    }

    private var focusSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if focusTimer.isOn {
                FocusTimerSection(timer: focusTimer)
            } else {
                PanelIntro(
                    symbol: QuotaPanelSection.pomodoro.symbol,
                    title: tr("Focus timer", "Timer de foco", "Temporizador de concentración"),
                    message: tr("Run a focus session and see the countdown on the notch.",
                                "Inicie uma sessão de foco e acompanhe a contagem no notch.",
                                "Inicia una sesión de concentración y sigue la cuenta atrás en el notch.")
                )
                ToolAction(tr("Enable Pomodoro", "Ativar Pomodoro", "Activar Pomodoro")) { focusTimer.setOn(true) }
            }
            focusTools
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panelSurface()
    }

    private var toolsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            workstation
            media
            systemStatus
            ProtectedToolsSection(tools: store.protectedTools, beforeOpeningWindow: beforeOpeningWindow)
            if let workflow = store.workflow, activityHost.map({ store.activityHosts[$0] != nil }) ?? true {
                WorkflowSection(model: workflow, permitsMeetingHandoff: store.meetingHandoff(from: activityHost)) {
                    beforeOpeningWindow()
                    QuotaPanel.shared.dismiss()
                }
            }
            if developerToolsEnabled {
                DeveloperToolsSection(tools: store.developerTools, accounts: store.accounts, beforeOpeningWindow: beforeOpeningWindow)
                    .padding(.top, 10)
                    .id(ActivityDestination.command)
            }
        }
    }

    private var clipboardSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            QuotaClipboardPage(history: store.clipboardHistory)
            fileShelf
            fileActions
            textTools
        }
    }
}

private extension NotchDetailView {
    var footer: some View {
        HStack(spacing: 7) {
            if section.wrappedValue == .tools {
                ToolAction(tr("Configure tools", "Configurar ferramentas", "Configurar herramientas")) {
                    beforeOpeningWindow()
                    SettingsWindow.shared.show(store: store, section: .tools)
                }
            } else {
                ToolAction(tr("Settings", "Ajustes", "Ajustes"), action: openSettings)
            }
            Spacer(minLength: 0)
            if fileShelfEnabled && section.wrappedValue != .clipboard {
                QuotaFileDrop(shelf: store.fileShelf) { selectedSection = .clipboard }
            }
            IconButton(store.loading ? "ellipsis" : "arrow.clockwise", label: tr("Refresh", "Atualizar", "Actualizar")) {
                Task { await store.refresh(force: true) }
            }
            Menu {
                Toggle(tr("Launch at login", "Abrir ao iniciar sessão", "Abrir al iniciar sesión"), isOn: login)
                if showsNotchToggle { Toggle(tr("Show notch", "Mostrar notch", "Mostrar notch"), isOn: $showNotch) }
                Divider()
                Button(tr("Quit Notch Limits", "Sair do Notch Limits", "Salir de Notch Limits")) { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis").iconFace().accessibilityHidden(true)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(tr("More actions", "Mais ações", "Más acciones"))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .glassChrome(in: Capsule())
    }

    private var login: Binding<Bool> {
        Binding(get: { launchAtLogin }, set: { on in
            launchAtLogin = on
            setLaunchAtLogin(on)
        })
    }
}

private struct PanelIntro: View {
    let symbol: String
    let title: String
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .frame(width: 30, height: 30)
                .background(Theme.selection, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Theme.panelHeading).accessibilityAddTraits(.isHeader)
                Text(message).font(Theme.body).foregroundStyle(Theme.ring)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct QuotaFileDrop: View {
    @ObservedObject var shelf: FileShelf
    @State private var targeting = false
    let didAdd: () -> Void

    var body: some View {
        if shelf.items.count < FileShelf.capacity {
            Label(tr("Drop files", "Soltar arquivos", "Soltar archivos"), systemImage: "tray")
                .font(Theme.control)
                .foregroundStyle(Theme.ring)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(targeting ? Theme.fillOn : Theme.fill, in: Capsule())
                .overlay {
                    FileShelfDropTarget(enabled: true, targeting: $targeting) { urls in
                        guard shelf.add(urls) else { return false }
                        didAdd()
                        return true
                    }
                    .accessibilityHidden(true)
                }
        }
    }
}

private struct QuotaClipboardPage: View {
    @ObservedObject var history: ClipboardHistory

    var body: some View {
        if history.isOn {
            ClipboardHistoryView(history: history)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                PanelIntro(
                    symbol: QuotaPanelSection.clipboard.symbol,
                    title: tr("Clipboard history", "Histórico de cópias", "Historial de copias"),
                    message: tr("Keep recent text copies in memory on this Mac.",
                                "Guarde cópias recentes de texto na memória deste Mac.",
                                "Guarda las copias recientes de texto en la memoria de este Mac.")
                )
                ToolAction(tr("Enable clipboard history", "Ativar histórico de cópias", "Activar historial de copias")) {
                    history.setOn(true)
                }
            }
            .padding(11)
            .panelSurface()
        }
    }
}
