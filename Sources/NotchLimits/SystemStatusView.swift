import Combine
import Network
import SwiftUI

struct SystemStatusFixture {
    let status: SystemStatus
    var showDetails = false
}

private struct SystemStatusFixtureKey: EnvironmentKey {
    static let defaultValue: SystemStatusFixture? = nil
}

extension EnvironmentValues {
    var systemStatusFixture: SystemStatusFixture? {
        get { self[SystemStatusFixtureKey.self] }
        set { self[SystemStatusFixtureKey.self] = newValue }
    }
}

@MainActor
struct SystemStatusSection: View {
    @AppStorage private var enabled: Bool
    @Environment(\.systemStatusFixture) private var fixture
    @State private var expanded = false
    private let beforeOpeningWindow: () -> Void

    init(defaults: UserDefaults, beforeOpeningWindow: @escaping () -> Void) {
        _enabled = AppStorage(wrappedValue: false, SystemStatus.preferenceKey, store: defaults)
        self.beforeOpeningWindow = beforeOpeningWindow
    }

    var body: some View {
        if enabled {
            Separator()
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Chip(tr("Mac status", "Status do Mac", "Estado del Mac"), on: expanded || fixture != nil) { expanded.toggle() }
                    Spacer()
                    IconButton("wrench.and.screwdriver", label: systemMaintenanceTitle) {
                        beforeOpeningWindow()
                        SystemMaintenanceWindow.shared.show()
                    }
                }
                if let fixture {
                    SystemStatusReadings(status: fixture.status, showDetails: fixture.showDetails)
                } else if expanded {
                    LiveSystemStatusReadings()
                }
            }
            .padding(.top, 8)
            .onDisappear { expanded = false }
        }
    }
}

private struct LiveSystemStatusReadings: View {
    @State private var status: SystemStatus?
    @State private var visible = false

    var body: some View {
        Group {
            if let status {
                SystemStatusReadings(status: status)
            } else {
                Text(tr("Reading Mac status…", "Lendo o status do Mac…", "Consultando el estado del Mac…")).secondaryText()
            }
        }
        .background(SystemWindowVisibility { visible = $0 })
        .task(id: visible) {
            if visible { await readWhileVisible() } else { status = nil }
        }
    }

    @MainActor
    private func readWhileVisible() async {
        let sampler = SystemStatusSampler()
        let monitor = NWPathMonitor()
        monitor.start(queue: DispatchQueue(label: "NotchLimits.SystemStatus.NetworkPath"))
        defer { monitor.cancel() }
        var warmedUp = false
        while !Task.isCancelled {
            let sample = await sampler.sample(path: warmedUp ? monitor.currentPath : nil)
            guard !Task.isCancelled else { return }
            status = sample
            warmedUp = true
            try? await Task.sleep(for: .seconds(3))
        }
    }
}

struct SystemStatusSettings: View {
    @AppStorage private var enabled: Bool

    init(defaults: UserDefaults) {
        _enabled = AppStorage(wrappedValue: false, SystemStatus.preferenceKey, store: defaults)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Tag(tr("Mac status", "Status do Mac", "Estado del Mac"))
            SettingsSwitch(
                title: tr("Show Mac status and tools", "Mostrar status e ferramentas do Mac", "Mostrar estado y herramientas del Mac"),
                isOn: enabled
            ) {
                enabled.toggle()
                if !enabled { SystemMaintenanceWindow.shared.disable() }
            }
            Text(tr(
                "System readings stay on this Mac and refresh while the section is open.",
                "As leituras do sistema ficam neste Mac e são atualizadas enquanto a seção está aberta.",
                "Las lecturas del sistema quedan en este Mac y se actualizan mientras la sección esté abierta."
            ))
            .secondaryText().fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct SystemStatusReadings: View {
    let status: SystemStatus
    @State private var showDetails: Bool

    init(status: SystemStatus, showDetails: Bool = false) {
        self.status = status
        _showDetails = State(initialValue: showDetails)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            row("CPU", value: percent(status.cpu))
            row(tr("GPU devices", "Dispositivos GPU", "Dispositivos GPU"),
                value: status.gpus.isEmpty ? unavailable : status.gpus.joined(separator: ", "))
            row(tr("RAM in use (est.)", "RAM em uso (est.)", "RAM en uso (est.)"), value: capacity(status.memory))
            row(tr("Home volume free", "Livre no volume pessoal", "Libre en el volumen personal"), value: capacity(status.volume))
            row(tr("Thermal state", "Estado térmico", "Estado térmico"), value: status.thermal?.statusLabel ?? unavailable)
            row(tr("Power source", "Fonte de energia", "Fuente de energía"), value: status.power?.source?.statusLabel ?? unavailable)
            row(tr("Low Power Mode", "Modo Pouca Energia", "Modo de bajo consumo"), value: onOff(status.power?.lowPowerMode))
            battery
            row(tr("Caps Lock", "Caps Lock", "Bloq Mayús"), value: onOff(status.capsLock))
            row(tr("Network path", "Rota de rede", "Ruta de red"), value: status.connection?.statusLabel ?? unavailable)
            row(tr("Wi-Fi radio", "Rádio Wi-Fi", "Radio Wi-Fi"), value: onOff(status.wifiPowered))
            row(tr("USB devices", "Dispositivos USB", "Dispositivos USB"),
                value: status.usb?.count.formatted(.number.locale(uiLocale)) ?? unavailable)
            if !status.interfaces.isEmpty || status.usb?.isEmpty == false {
                Chip(tr("Network and USB details", "Detalhes de rede e USB", "Detalles de red y USB"), on: showDetails) {
                    showDetails.toggle()
                }
                if showDetails { deviceDetails }
            }
        }
        .padding(.bottom, 5)
    }

    @ViewBuilder private var battery: some View {
        if let battery = status.power?.internalBattery {
            let level = percent(battery.charge)
            let charging = battery.charging.map { on in
                on ? tr("Charging", "Carregando", "Cargando") : tr("Charge inactive", "Carga inativa", "Carga inactiva")
            }
            row(tr("Battery", "Bateria", "Batería"), value: charging.map { "\(level) · \($0)" } ?? level)
            row(tr("Battery condition", "Condição da bateria", "Estado de la batería"),
                value: battery.health?.statusLabel ?? unavailable)
        } else {
            row(tr("Battery", "Bateria", "Batería"), value: status.power == nil ? unavailable : tr(
                "No internal battery reported", "Nenhuma bateria interna informada", "Sin batería interna detectada"
            ))
        }
    }

    private var deviceDetails: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 5) {
                network
                usb
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: 125)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var network: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(status.interfaces) { interface in
                VStack(alignment: .leading, spacing: 3) {
                    row("\(interface.kind.statusLabel) · \(interface.name)", value: traffic(interface.rate, perSecond: true))
                    Text(traffic(interface.totals, perSecond: false))
                        .secondaryText()
                }
            }
        }
    }

    private var usb: some View {
        ForEach(status.usb ?? []) { device in
            let identifiers = [device.vendor, device.product].map { $0.map { String(format: "%04X", $0) } ?? "—" }
            row(device.name ?? tr("USB device", "Dispositivo USB", "Dispositivo USB"),
                value: identifiers.joined(separator: " / "))
        }
    }

    private func row(_ label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label).foregroundStyle(Theme.ring)
            Spacer(minLength: 4)
            Text(value).multilineTextAlignment(.trailing).monospacedDigit()
        }
        .font(Theme.body)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private var unavailable: String { tr("Unavailable", "Indisponível", "No disponible") }

    private func percent(_ amount: Double?) -> String {
        amount?.formatted(.percent.precision(.fractionLength(0)).locale(uiLocale)) ?? unavailable
    }

    private func bytes(_ amount: UInt64) -> String {
        let signed = Int64(clamping: amount)
        return signed.formatted(.byteCount(style: .file).locale(uiLocale))
    }

    private func capacity(_ capacity: SystemByteCapacity?) -> String {
        guard let capacity else { return unavailable }
        return "\(bytes(capacity.amount)) / \(bytes(capacity.total))"
    }

    private func onOff(_ on: Bool?) -> String {
        guard let on else { return unavailable }
        return on ? tr("On", "Ligado", "Activado") : tr("Off", "Desligado", "Desactivado")
    }

    private func traffic(_ amount: SystemNetworkBytes?, perSecond: Bool) -> String {
        guard let amount else { return unavailable }
        let suffix = perSecond ? "/s" : ""
        let received = bytes(amount.received) + suffix
        let sent = bytes(amount.sent) + suffix
        if perSecond { return tr("In \(received) · Out \(sent)", "Ent. \(received) · Saída \(sent)", "Ent. \(received) · Sal. \(sent)") }
        return tr("Total in \(received) · out \(sent)", "Total ent. \(received) · saída \(sent)", "Total ent. \(received) · sal. \(sent)")
    }
}

private struct SystemWindowVisibility: NSViewRepresentable {
    let changed: (Bool) -> Void

    func makeNSView(context: Context) -> Probe {
        let view = Probe()
        view.changed = changed
        return view
    }

    func updateNSView(_ view: Probe, context: Context) {
        view.changed = changed
    }

    final class Probe: NSView {
        var changed: ((Bool) -> Void)?
        private var observer: AnyCancellable?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observer = window.map { window in
                NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification, object: window)
                    .sink { [weak self] _ in self?.report() }
            }
            report()
        }

        private func report() {
            Task { @MainActor [weak self] in
                guard let self else { return }
                changed?(window?.occlusionState.contains(.visible) == true)
            }
        }
    }
}
