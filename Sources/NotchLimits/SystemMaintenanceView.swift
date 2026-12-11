import AVFoundation
import SwiftUI

@MainActor
struct SystemMaintenanceView: View {
    @ObservedObject var alerts: SystemChargeAlerts
    private let fixture: SystemMaintenanceAvailability?
    @State private var availability: SystemMaintenanceAvailability
    private let maxHeight: CGFloat
    @State private var fileStatus: String?
    @State private var removalStatus: String?
    @State private var selectedApp: SystemAppRemoval?
    @State private var confirmTrash = false
    @State private var openError: String?
    @State private var checkingRelease = false
    @State private var releaseStatus: String?

    init(alerts: SystemChargeAlerts, fixture: SystemMaintenanceAvailability? = nil, maxHeight: CGFloat = 780) {
        self.alerts = alerts
        self.fixture = fixture
        self.maxHeight = maxHeight
        _availability = State(initialValue: fixture ?? .read())
    }

    var body: some View {
        ScrollViewReader { proxy in
            maintenanceScroll.onChange(of: alerts.batteryFocusRequest, initial: true) { _, request in
                if request != nil { proxy.scrollTo("battery-alerts", anchor: .top) }
            }
        }
        .frame(width: Theme.panelWidth)
        .frame(maxHeight: maxHeight)
        .background(Theme.ground)
        .foregroundStyle(.white)
        .fixedSize(horizontal: false, vertical: true)
        .task {
            guard fixture == nil else { return }
            await alerts.refreshPermission()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            guard fixture == nil else { return }
            availability = .read()
            Task { await alerts.refreshPermission() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            if fixture == nil { availability = .read() }
        }
    }

    private var maintenanceScroll: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                displays(availability.displays)
                permissions(availability.permissions)
                chargeAlerts.id("battery-alerts")
                filePermissions
                updates
                applications
                otherTools(weather: availability.weather)
                if let openError { WarningLine(openError) }
            }
            .padding(.horizontal, 20).padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func displays(_ displays: [SystemDisplayReading]) -> some View {
        section(tr("Displays and keyboard", "Telas e teclado", "Pantallas y teclado")) {
            ForEach(displays) { display in
                let kind = display.internalDisplay ? tr("Built-in", "Integrada", "Integrada") : tr("External", "Externa", "Externa")
                Text("\(display.name) · \(kind) · \(refreshLabel(display))").font(Theme.body)
            }
            help(tr(
                "Use Displays for refresh rate, brightness and Night Shift, and Keyboard for backlight.",
                "Use Telas para frequência, brilho e Night Shift, e Teclado para iluminação.",
                "Usa Pantallas para frecuencia, brillo y Night Shift, y Teclado para retroiluminación."
            ))
            settingsButton
        }
    }

    private func refreshLabel(_ display: SystemDisplayReading) -> String {
        if let rate = display.refreshRate {
            return "\(rate.formatted(.number.precision(.fractionLength(0...2)).locale(uiLocale))) Hz"
        }
        if let maxRate = display.maximum {
            return tr("up to \(maxRate) Hz", "até \(maxRate) Hz", "hasta \(maxRate) Hz")
        }
        return tr("Refresh rate unavailable", "Frequência indisponível", "Frecuencia no disponible")
    }

    private func permissions(_ permissions: SystemPermissionReadings) -> some View {
        section(tr("App permissions", "Permissões do app", "Permisos de la app")) {
            permission(tr("Camera", "Câmera", "Cámara"), status: authorization(permissions.camera))
            permission(tr("Microphone", "Microfone", "Micrófono"), status: authorization(permissions.microphone))
            permission(tr("Screen recording", "Gravação de tela", "Grabación de pantalla"), status: access(permissions.screenCapture))
            permission(tr("Accessibility", "Acessibilidade", "Accesibilidad"), status: access(permissions.accessibility))
            help(tr(
                "Manage these permissions in System Settings › Privacy & Security.",
                "Gerencie essas permissões em Ajustes do Sistema › Privacidade e Segurança.",
                "Gestiona estos permisos en Ajustes del Sistema › Privacidad y seguridad."
            ))
        }
    }

    private var chargeAlerts: some View {
        section(tr("Battery alerts", "Alertas de bateria", "Avisos de batería")) {
            help(tr(
                "Set one alert for this session. It ends after notifying you or when the app quits.",
                "Defina um alerta para esta sessão. Ele termina após avisar você ou ao fechar o app.",
                "Define un aviso para esta sesión. Termina después de avisarte o al salir de la app."
            ))
            if !availability.battery || alerts.failure == .battery {
                WarningLine(tr("Internal battery unavailable", "Bateria interna indisponível", "Batería interna no disponible"))
            }
            if alerts.failure == .observation {
                WarningLine(tr("Could not monitor the battery", "Falha ao monitorar a bateria", "No se pudo vigilar la batería"))
            }
            if alerts.checkingPermission {
                help(tr("Checking permission…", "Consultando permissão…", "Consultando permiso…"))
            }
            if alerts.authorized || alerts.inboxAvailable {
                help(alerts.inboxAvailable ? inboxChannels : tr("macOS banners", "Avisos do macOS", "Avisos de macOS"))
                HStack {
                    ForEach(SystemChargeAlert.allCases, id: \.self) { alert in
                        Chip(alert.label, on: alerts.armed == alert) {
                            if alerts.armed == alert { alerts.stop() } else { alerts.arm(alert) }
                        }
                    }
                }
                .disabled(!availability.battery || alerts.checkingPermission)
            }
            if availability.battery && alerts.permissionDenied {
                help(tr(
                    "Allow Notch Limits in System Settings › Notifications to use alerts.",
                    "Permita o Notch Limits em Ajustes do Sistema › Notificações para usar alertas.",
                    "Permite Notch Limits en Ajustes del Sistema › Notificaciones para usar avisos."
                ))
            } else if availability.battery && !alerts.authorized && !alerts.checkingPermission {
                Chip(tr("Request notification permission", "Pedir permissão de notificações", "Solicitar permiso de notificaciones"),
                     on: false) {
                    Task { await alerts.requestPermission() }
                }
            }
        }
    }

    private var inboxChannels: String {
        alerts.authorized
            ? tr("Inbox and macOS banners", "Caixa e avisos do macOS", "Bandeja y avisos de macOS")
            : tr("Notification inbox", "Caixa de notificações", "Bandeja de notificaciones")
    }

    private var filePermissions: some View {
        section(tr("File permissions", "Permissões do arquivo", "Permisos de archivo")) {
            help(tr(
                "Read Unix mode bits for a file or folder you choose.",
                "Veja as permissões Unix de um arquivo ou pasta que você escolher.",
                "Consulta los permisos Unix del archivo o carpeta que elijas."
            ))
            Chip(tr("Choose file or folder…", "Escolher arquivo ou pasta…", "Elegir archivo o carpeta…"), on: false) {
                SystemMaintenanceWindow.shared.chooseFile(inspect)
            }
            if let fileStatus { help(fileStatus) }
        }
    }

    private var updates: some View {
        section(tr("Notch Limits updates", "Atualizações do Notch Limits", "Actualizaciones de Notch Limits")) {
            if let installed = availability.installedVersion {
                help(tr("Installed \(installed)", "Versão instalada \(installed)", "Versión instalada \(installed)"))
            }
            HStack {
                Chip(tr("Check GitHub", "Consultar GitHub", "Consultar GitHub"), on: checkingRelease, action: checkRelease)
                    .disabled(checkingRelease)
                Chip(tr("Open releases", "Abrir versões", "Abrir versiones"), on: false) {
                    open(URL(string: "https://github.com/matheusm/notch-limits/releases"))
                }
            }
            if let releaseStatus { help(releaseStatus) }
        }
    }

    private var applications: some View {
        section(tr("Remove an application", "Remover um aplicativo", "Quitar una aplicación")) {
            help(tr(
                "Move an app from Applications to the Trash. For components and app data, use the vendor’s uninstaller.",
                "Mova um app de Aplicativos para o Lixo. Para componentes e dados, use o desinstalador do fornecedor.",
                "Mueve una app de Aplicaciones a la Papelera. Para componentes y datos, usa el desinstalador del proveedor."
            ))
            HStack {
                Chip(tr("Choose app…", "Escolher app…", "Elegir app…"), on: false) {
                    SystemMaintenanceWindow.shared.chooseApplication(selectApp)
                }
                if selectedApp != nil {
                    Chip(tr("Review removal…", "Revisar remoção…", "Revisar eliminación…"), on: false) { confirmTrash = true }
                }
            }
            if let removalStatus { help(removalStatus) }
        }
        .alert(
            tr("Move app to Trash?", "Mover app para o Lixo?", "¿Mover la app a la Papelera?"),
            isPresented: $confirmTrash,
            presenting: selectedApp
        ) { app in
            Button(tr("Cancel", "Cancelar", "Cancelar"), role: .cancel) {}
            Button(tr("Move to Trash", "Mover para o Lixo", "Mover a la Papelera"), role: .destructive) { trash(app) }
        } message: { app in
            Text(app.url.path)
        }
    }

    private func otherTools(weather: URL?) -> some View {
        section(tr("Desktop tools", "Ferramentas do desktop", "Herramientas de escritorio")) {
            HStack {
                Chip(tr("Open Weather", "Abrir Tempo", "Abrir Tiempo"), on: false) { open(weather) }.disabled(weather == nil)
                Chip(tr("Open Pip", "Abrir Pip", "Abrir Pip"), on: false) { SystemCompanionWindow.shared.show() }
            }
        }
    }

    private var settingsButton: some View {
        Chip(tr("Open System Settings", "Abrir Ajustes do Sistema", "Abrir Ajustes del Sistema"), on: false) {
            open(NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.systempreferences"))
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Tag(title).accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func help(_ text: String) -> some View {
        Text(text).secondaryText().fixedSize(horizontal: false, vertical: true)
    }

    private func permission(_ title: String, status: String) -> some View {
        HStack {
            Text(title).foregroundStyle(Theme.ring)
            Spacer()
            Text(status)
        }
        .font(Theme.body)
        .accessibilityElement(children: .combine)
    }

    private func access(_ allowed: Bool) -> String {
        allowed ? tr("Allowed", "Permitido", "Permitido") : tr("No access", "Sem acesso", "Sin acceso")
    }

    private func authorization(_ status: AVAuthorizationStatus) -> String {
        switch status {
        case .authorized: return access(true)
        case .restricted: return tr("Restricted", "Restrito", "Restringido")
        case .denied: return access(false)
        default: return tr("Not requested", "Não solicitado", "Sin solicitar")
        }
    }
}

private extension SystemMaintenanceView {
    func open(_ url: URL?) {
        if let url, NSWorkspace.shared.open(url) {
            openError = nil
        } else {
            openError = tr("Could not open the requested destination.", "Não foi possível abrir o destino.", "No se pudo abrir el destino.")
        }
    }

    func inspect(_ file: URL) {
        if let details = try? SystemFileMode(url: file) {
            fileStatus = "\(details.name) · \(details.permissions)"
        } else {
            fileStatus = tr("Unable to read the selected item.", "Não foi possível ler o item.", "No se pudo leer el elemento.")
        }
    }

    func selectApp(_ url: URL) {
        selectedApp = SystemAppRemoval.candidate(url)
        if let selectedApp {
            removalStatus = selectedApp.url.lastPathComponent
        } else {
            removalStatus = tr(
                "Choose a closed third-party app directly in Applications.",
                "Escolha um app de terceiros fechado diretamente em Aplicativos.",
                "Elige una app de terceros cerrada directamente en Aplicaciones."
            )
        }
    }

    func trash(_ app: SystemAppRemoval) {
        guard SystemAppRemoval.candidate(app.url) == app else {
            removalStatus = tr("This app is no longer eligible.", "Este app não pode mais ser removido.", "Esta app ya no se puede quitar.")
            selectedApp = nil
            return
        }
        do {
            try FileManager.default.trashItem(at: app.url, resultingItemURL: nil)
            removalStatus = tr("App moved to the Trash.", "App movido para o Lixo.", "App movida a la Papelera.")
        } catch {
            removalStatus = tr(
                "Could not move this app to the Trash.",
                "Não foi possível mover este app para o Lixo.",
                "No se pudo mover esta app a la Papelera."
            )
        }
        selectedApp = nil
    }

    func checkRelease() {
        checkingRelease = true
        releaseStatus = nil
        Task {
            defer { checkingRelease = false }
            do {
                switch try await SystemReleaseCheck.fetch() {
                case .available(let tag):
                    releaseStatus = tr("Available \(tag)", "Disponível \(tag)", "Disponible \(tag)")
                case .current(let tag):
                    releaseStatus = tr("Up to date · latest \(tag)", "Atualizado · última \(tag)", "Al día · última \(tag)")
                case .unknownInstalled(let tag):
                    releaseStatus = tr(
                        "Latest \(tag) · installed version unavailable",
                        "Última \(tag) · versão instalada indisponível",
                        "Última \(tag) · versión instalada no disponible"
                    )
                }
            } catch {
                releaseStatus = tr("Update check failed.", "A consulta falhou.", "Falló la consulta de actualizaciones.")
            }
        }
    }
}

struct SystemMaintenanceAvailability {
    let displays: [SystemDisplayReading]
    let permissions: SystemPermissionReadings
    let battery: Bool
    let weather: URL?
    let installedVersion: String?

    @MainActor static func read() -> Self {
        Self(
            displays: SystemDisplayReading.read(),
            permissions: SystemPermissionReadings.read(),
            battery: SystemStatusSampler.power(lowPowerMode: false)?.internalBattery?.charge != nil,
            weather: NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.weather"),
            installedVersion: SystemReleaseCheck.installed
        )
    }
}
