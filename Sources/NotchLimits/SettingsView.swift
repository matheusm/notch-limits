import SwiftUI

@MainActor
struct SettingsView: View {
    @ObservedObject var model: AccountSettings
    @ObservedObject var notifications: NotificationSettings
    @ObservedObject private var shortcut: QuotaShortcut
    @ObservedObject private var history: QuotaHistory
    private let focusTimer: FocusTimer
    private let focusUtility: FocusUtility
    private let clipboardHistory: ClipboardHistory
    private let clockSettings: NotchClockSettings
    private let developerToolsSettings: DeveloperToolsSettings
    private let workflow: WorkflowModel?
    private let protectedTools: ProtectedToolsSettings
    private let mediaSettings: CatalogMediaSettings
    private let systemStatusSettings: SystemStatusSettings
    private let fileActionsSettings: FileActionsSettings
    private let panelControls: PanelControlsSettings
    private let textToolsSettings: TextToolsSettings
    @AppStorage private var notchAppearance: NotchAppearance
    @AppStorage private var showFileShelf: Bool
    @AppStorage private var showWorkstation: Bool
    @State private var restoreQuotas: Bool
    @ObservedObject private var navigation: SettingsNavigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let setQuotaRestoration: (Bool) -> Void
    /// Acima disso a lista rola; SettingsWindow passa a altura da tela, lida na borda
    let maxHeight: CGFloat

    init(model: AccountSettings,
         notifications: NotificationSettings,
         history: QuotaHistory? = nil,
         maxHeight: CGFloat = 520,
         defaults: UserDefaults = .standard,
         shortcut: QuotaShortcut? = nil,
         restoreQuotas: Bool = false,
         focusTimer: FocusTimer? = nil,
         focusUtility: FocusUtility? = nil,
         clipboardHistory: ClipboardHistory? = nil,
         developerTools: DeveloperTools? = nil,
         workflow: WorkflowModel? = nil,
         protectedTools: ProtectedTools? = nil,
         initialSection: SettingsSection = .accounts,
         navigation: SettingsNavigation? = nil,
         setQuotaRestoration: @escaping (Bool) -> Void = { _ in }) {
        self.model = model
        self.notifications = notifications
        self.shortcut = shortcut ?? QuotaShortcut()
        _restoreQuotas = State(initialValue: restoreQuotas)
        self.navigation = navigation ?? SettingsNavigation(section: initialSection)
        self.setQuotaRestoration = setQuotaRestoration
        self.history = history ?? QuotaHistory()
        self.focusTimer = focusTimer ?? FocusTimer()
        self.focusUtility = focusUtility ?? FocusUtility()
        self.clipboardHistory = clipboardHistory ?? ClipboardHistory()
        clockSettings = NotchClockSettings(defaults: defaults)
        developerToolsSettings = DeveloperToolsSettings(tools: developerTools ?? DeveloperTools(), defaults: defaults)
        self.workflow = workflow
        self.protectedTools = ProtectedToolsSettings(tools: protectedTools ?? ProtectedTools())
        mediaSettings = CatalogMediaSettings(defaults: defaults)
        systemStatusSettings = SystemStatusSettings(defaults: defaults)
        fileActionsSettings = FileActionsSettings(defaults: defaults)
        self.maxHeight = maxHeight
        panelControls = PanelControlsSettings(defaults: defaults)
        _notchAppearance = AppStorage(
            wrappedValue: NotchAppearance.defaultChoice, NotchAppearance.preferenceKey, store: defaults
        )
        textToolsSettings = TextToolsSettings(defaults: defaults)
        _showFileShelf = AppStorage(wrappedValue: false, FileShelf.preferenceKey, store: defaults)
        _showWorkstation = AppStorage(wrappedValue: false, WorkstationLibrary.enabledKey, store: defaults)
    }

    var body: some View {
        VStack(spacing: 0) {
            SettingsChrome(section: $navigation.section, openQuotas: shortcut.openFromSettings)
            ZStack(alignment: .topLeading) {
                ScrollView { content.frame(maxWidth: .infinity, alignment: .leading).padding(20) }
                    .scrollBounceBehavior(.basedOnSize)
                    .id(navigation.section)
                    .transition(.opacity)
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: navigation.section)
        }
        .frame(width: 440, height: maxHeight)
        .modifier(SettingsFrame(appearance: notchAppearance))
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsPaneHeader(section: navigation.section)
            switch navigation.section {
            case .accounts:
                SettingsGroup { accountsSection }
                SettingsGroup {
                    quotaSection
                    Separator()
                    historySection
                }
                SettingsGroup { notificationsSection }
            case .notch:
                NotchAppearanceSettings(appearance: $notchAppearance)
                SettingsGroup { notchSection }
                SettingsGroup { SettingsKeyboardSection(shortcut: shortcut) }
            case .pomodoro:
                SettingsGroup { FocusTimerSettings(timer: focusTimer) }
                SettingsGroup { FocusUtilitySettings(utility: focusUtility) }
            case .clipboard:
                SettingsGroup { ClipboardHistorySettings(history: clipboardHistory) }
                SettingsGroup {
                    filesSection
                    Separator()
                    textToolsSettings
                }
            case .tools:
                toolSettings
            }
        }
    }

    private var toolSettings: some View {
        Group {
            SettingsGroup {
                let shortcuts = tr("Shortcuts and favorites", "Atalhos e favoritos", "Atajos y favoritos")
                SettingsSwitch(title: shortcuts, isOn: showWorkstation) {
                    showWorkstation.toggle()
                    if !showWorkstation { WorkstationWindow.shared.dismiss() }
                }
                if let workflow {
                    Separator()
                    WorkflowSettings(model: workflow)
                }
            }
            SettingsGroup {
                mediaSettings
                Separator()
                systemStatusSettings
                Separator()
                protectedTools
            }
            SettingsGroup { developerToolsSettings }
        }
    }

    private var accountsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(model.list) { account in
                AccountSettingsRow(
                    account: account,
                    model: model,
                    isFirst: account.id == model.list.first?.id,
                    isLast: account.id == model.list.last?.id
                )
                .padding(.vertical, 6)
                if account.id != model.list.last?.id { Separator() }
            }
            if let error = model.saveError {
                WarningLine(error).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
            }
            Text(tr(
                "Accounts in ~/.claude* and ~/.codex* are found automatically. Changes are saved to "
                    + "~/.config/notch-limits/accounts.json; add folders kept elsewhere there by hand.",
                "Contas em ~/.claude* e ~/.codex* são encontradas automaticamente. As mudanças são salvas em "
                    + "~/.config/notch-limits/accounts.json; adicione lá, à mão, pastas que ficam em outro lugar.",
                "Las cuentas en ~/.claude* y ~/.codex* se detectan automáticamente. Los cambios se guardan en "
                    + "~/.config/notch-limits/accounts.json; agrega allí a mano las carpetas que estén en otro lugar."
            ))
            .secondaryText()
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 8)
        }
    }

    private var notchSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Tag(tr("Notch panel", "Painel do notch", "Panel del notch")).accessibilityAddTraits(.isHeader)
            panelControls
            clockSettings
        }
    }

    private var filesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Tag(tr("Files", "Arquivos", "Archivos")).accessibilityAddTraits(.isHeader)
            let shelf = tr("Show file shelf", "Mostrar prateleira de arquivos", "Mostrar estante de archivos")
            SettingsSwitch(title: shelf, isOn: showFileShelf) {
                showFileShelf.toggle()
            }
            fileActionsSettings
        }
    }

    private var quotaSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Tag(tr("Quota readings", "Leituras de uso", "Lecturas de uso"))
            let restore = tr("Restore last readings on startup",
                             "Restaurar últimas leituras ao abrir",
                             "Restaurar últimas lecturas al abrir")
            SettingsSwitch(title: restore, isOn: restoreQuotas) {
                restoreQuotas.toggle()
                setQuotaRestoration(restoreQuotas)
            }
            Text(tr(
                "Keep quota readings on this Mac and show them until a new reading is available.",
                "Salva leituras de uso neste Mac para exibi-las até receber uma nova leitura.",
                "Guarda las lecturas de uso en este Mac para mostrarlas hasta recibir una nueva lectura."
            ))
            .secondaryText()
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Tag(tr("Quota history", "Histórico de cotas", "Historial de cuotas"))
            HStack(spacing: 6) {
                let keep = tr("Keep local history", "Guardar histórico local", "Guardar historial local")
                SettingsSwitch(title: keep, isOn: history.isOn) {
                    history.setOn(!history.isOn)
                }
                if history.isOn {
                    IconButton("trash", label: tr("Clear quota history", "Limpar histórico de cotas", "Borrar historial de cuotas")) {
                        history.clear()
                    }
                }
            }
            Text(tr(
                "Keeps daily peaks for 7 days (UTC) on this Mac. Turning it off erases the history.",
                "Guarda os picos diários por 7 dias (UTC) neste Mac. Desativar apaga o histórico.",
                "Guarda los picos diarios durante 7 días (UTC) en este Mac. Al desactivarlo se borra el historial."
            ))
            .secondaryText()
            .fixedSize(horizontal: false, vertical: true)
            if let error = history.error {
                WarningLine(error).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var notificationsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Tag(tr("Notifications", "Notificações", "Notificaciones"))
            SettingsSwitch(
                title: tr(
                    "Notify at 90% and when a limit resets",
                    "Avisar em 90% e quando um limite resetar",
                    "Avisar al 90% y cuando un límite se reinicie"
                ),
                isOn: notifications.isOn
            ) {
                let on = !notifications.isOn
                Task { await notifications.setOn(on) }
            }
            if notifications.denied {
                Text(tr(
                    "Notifications for Notch Limits are off in System Settings → Notifications.",
                    "As notificações do Notch Limits estão desativadas em Ajustes do Sistema → Notificações.",
                    "Las notificaciones de Notch Limits están desactivadas en Ajustes del Sistema → Notificaciones."
                ))
                .secondaryText()
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
