import SwiftUI
import Testing
@testable import NotchLimits

extension Snapshots {
    @Test(arguments: [true, false])
    func macStatusPanels(populated: Bool) throws {
        defaults.set(true, forKey: SystemStatus.preferenceKey)
        let model = NotchModel()
        model.expanded = true
        let store = fixtureStore()
        let status = SystemStatusFixture(status: populated ? systemStatusFixture : SystemStatus())
        let suffix = populated ? "available" : "unavailable"
        let notch = NotchView(store: store, model: model, openSettings: {}, launchAtLogin: { false }, defaults: defaults)
            .environment(\.initialQuotaPanelSection, .tools)
            .frame(width: 460)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 28)
        let overview = notch.environment(\.systemStatusFixture, status)
        try Snapshot.render(overview, backdrop: true, appearance: nil, name: "system-status-notch-\(suffix)")
        guard populated else { return }
        model.floating = true
        try Snapshot.render(overview, backdrop: true, appearance: nil, name: "system-status-floating")
        model.floating = false
        model.panelHeight = 830
        let detail = notch.environment(\.systemStatusFixture, SystemStatusFixture(status: status.status, showDetails: true))
        try Snapshot.render(detail, backdrop: true, appearance: nil, name: "system-status-device-details")
        let menu = ContentView(store: store, launchAtLogin: false, defaults: defaults)
            .environment(\.initialQuotaPanelSection, .tools)
            .environment(\.systemStatusFixture, status)
        try Snapshot.render(menu, backdrop: false, appearance: .aqua, name: "system-status-menu")
        let panel = QuotaPanel.makePanel(menu, maxHeight: 720)
        try Snapshot.render(window: panel, name: "system-status-keyboard")
    }

    @Test func systemSettingsAndMaintenance() throws {
        defaults.set(true, forKey: SystemStatus.preferenceKey)
        let home = settingsHome()
        let settings = AccountSettings(file: home.file, home: home.dir.path) { _ in }
        settings.reload()
        let view = SettingsView(
            model: settings,
            notifications: notifications(on: false),
            maxHeight: 1_500,
            defaults: defaults,
            initialSection: .tools
        )
        try Snapshot.render(window: SettingsWindow.makeWindow(view), name: "system-status-settings")

        let alerts = SystemChargeAlerts(
            charge: { 0.64 },
            post: { _ in },
            inboxEnabled: { true },
            subscribe: { _ in {} }
        )
        alerts.arm(.low)
        defer { alerts.stop() }
        let fixture = SystemMaintenanceAvailability(
            displays: [
                SystemDisplayReading(id: 1, name: "Built-in Retina Display", internalDisplay: true, refreshRate: nil, maximum: 120),
                SystemDisplayReading(id: 2, name: "Studio Display", internalDisplay: false, refreshRate: 60, maximum: 60),
            ],
            permissions: SystemPermissionReadings(
                camera: .notDetermined, microphone: .denied, screenCapture: false, accessibility: true
            ),
            battery: true,
            weather: URL(fileURLWithPath: "/mock/Weather.app"),
            installedVersion: "1.2.0"
        )
        let maintenance = SystemMaintenanceView(alerts: alerts, fixture: fixture)
        try Snapshot.render(window: SystemMaintenanceWindow.makeWindow(maintenance), name: "system-maintenance")
        let compact = SystemMaintenanceView(alerts: alerts, fixture: fixture, maxHeight: 360)
        try Snapshot.render(window: SystemMaintenanceWindow.makeWindow(compact), name: "system-maintenance-scroll")
        try Snapshot.render(window: SystemCompanionWindow.makeWindow(), name: "system-companion")
    }

    private var systemStatusFixture: SystemStatus {
        SystemStatus(
            cpu: 0.24,
            gpus: ["Apple M3 Pro"],
            memory: SystemByteCapacity(amount: 11_230_000_000, total: 18_000_000_000),
            volume: SystemByteCapacity(amount: 288_000_000_000, total: 494_000_000_000),
            power: SystemPower(source: .adapter, internalBattery: batteryFixture, lowPowerMode: false),
            thermal: .nominal,
            usb: [SystemUSBDevice(id: 1, name: "USB audio interface", vendor: 0x1209, product: 0x0013)],
            connection: .available,
            wifiPowered: true,
            interfaces: [
                SystemNetworkInterface(
                    name: "en0",
                    kind: .wifi,
                    totals: SystemNetworkBytes(received: 1_445_000_000, sent: 311_000_000),
                    rate: SystemNetworkBytes(received: 140_000, sent: 6_000)
                ),
            ],
            capsLock: false
        )
    }

    private var batteryFixture: SystemBattery? {
        SystemBattery([
            "Type": "InternalBattery",
            "Is Present": true,
            "Current Capacity": 64,
            "Max Capacity": 100,
            "Is Charging": true,
            "BatteryHealth": "Good",
        ])
    }
}
