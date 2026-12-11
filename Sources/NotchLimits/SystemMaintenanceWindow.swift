import SwiftUI
import UniformTypeIdentifiers

var systemMaintenanceTitle: String { tr("Mac tools", "Ferramentas do Mac", "Herramientas del Mac") }

@MainActor
final class SystemMaintenanceWindow: NSObject, NSWindowDelegate {
    static let shared = SystemMaintenanceWindow()
    private var window: NSWindow?
    private let alerts = SystemChargeAlerts(
        charge: { SystemStatusSampler.power(lowPowerMode: false)?.internalBattery?.charge },
        post: { SystemNotifications.shared.post($0) },
        inboxEnabled: { ProtectedTools.shared.inboxEnabled },
        emit: { id, alert in SystemMaintenanceWindow.shared.receiveChargeAlert(id, alert: alert) }
    )

    func reconcileChargeAlert() {
        alerts.reconcile()
        if alerts.armed != nil { Task { await alerts.refreshPermission() } }
    }

    func refreshChargeChannels() { alerts.refreshInboxAvailability() }

    private func receiveChargeAlert(_ id: UUID, alert: SystemChargeAlert) {
        let now = ContinuousClock.now
        ProtectedTools.shared.receiveEvent(InboxEvent(
            id: id.uuidString,
            kind: .battery,
            title: tr("Mac battery", "Bateria do Mac", "Batería del Mac"),
            context: alert.label,
            admittedAt: now,
            expiresAt: now + .seconds(300),
            action: .viewBattery
        )) { [weak self] beforeHandoff in
            guard let self, UserDefaults.standard.bool(forKey: SystemStatus.preferenceKey),
                  SystemStatusSampler.power(lowPowerMode: false)?.internalBattery != nil, beforeHandoff()
            else { return .unavailable }
            show()
            alerts.focusBattery()
            return .handedOff
        }
    }

    func show() {
        QuotaPanel.shared.dismiss()
        let window = window ?? makeLiveWindow()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func makeLiveWindow() -> NSWindow {
        let height = min(780, (NSScreen.main?.visibleFrame.height ?? 840) - 60)
        let view = SystemMaintenanceView(alerts: alerts, maxHeight: height)
        let window = Self.makeWindow(view)
        window.delegate = self
        window.center()
        self.window = window
        return window
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
        alerts.clearBatteryFocus()
    }

    func disable() {
        window?.close()
        alerts.stop()
        ProtectedTools.shared.invalidateInboxEvents(kind: .battery)
        SystemCompanionWindow.shared.close()
    }

    static func makeWindow(_ view: SystemMaintenanceView) -> NSWindow {
        let host = NSHostingController(rootView: view)
        let window = NSWindow(contentViewController: host)
        window.title = systemMaintenanceTitle
        window.styleMask = [.titled, .closable]
        window.titlebarAppearsTransparent = true
        window.backgroundColor = .black
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        window.setContentSize(host.view.fittingSize)
        return window
    }

    func chooseApplication(_ completion: @escaping (URL) -> Void) {
        pick(
            title: tr("Choose an app to review", "Escolher app para revisar", "Elegir una app para revisar"),
            types: [.applicationBundle],
            directories: false,
            completion
        )
    }

    func chooseFile(_ completion: @escaping (URL) -> Void) {
        pick(
            title: tr("Choose a file or folder to inspect", "Escolher arquivo ou pasta", "Elegir archivo o carpeta"),
            types: [.item],
            directories: true,
            completion
        )
    }

    private func pick(title: String, types: [UTType], directories: Bool, _ completion: @escaping (URL) -> Void) {
        guard let window, window.attachedSheet == nil else { return }
        let panel = NSOpenPanel()
        panel.title = title
        panel.prompt = tr("Choose", "Escolher", "Elegir")
        panel.allowedContentTypes = types
        panel.canChooseDirectories = directories
        panel.resolvesAliases = false
        panel.allowsMultipleSelection = false
        panel.beginSheetModal(for: window) { result in
            if result == .OK, let url = panel.url { completion(url) }
        }
    }
}

@MainActor
final class SystemCompanionWindow {
    static let shared = SystemCompanionWindow()
    private var window: NSWindow?

    func show() {
        let window = window ?? Self.makeWindow()
        if self.window == nil { window.center() }
        self.window = window
        window.makeKeyAndOrderFront(nil)
    }

    func close() {
        window?.close()
        window = nil
    }

    static func makeWindow() -> NSWindow {
        let host = NSHostingController(rootView: SystemCompanionView())
        let window = NSPanel(contentViewController: host)
        window.title = tr("Pip", "Pip", "Pip")
        window.styleMask = [.titled, .closable, .utilityWindow]
        window.titlebarAppearsTransparent = true
        window.isFloatingPanel = true
        window.hidesOnDeactivate = false
        window.backgroundColor = .black
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        window.setContentSize(host.view.fittingSize)
        return window
    }
}
