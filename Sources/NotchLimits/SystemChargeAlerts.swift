import Foundation
import IOKit.ps
import UserNotifications

enum SystemChargeAlert: CaseIterable {
    case low, high

    var label: String {
        switch self {
        case .low: return tr("At or below 20%", "Em 20% ou menos", "Al 20% o menos")
        case .high: return tr("At or above 80%", "Em 80% ou mais", "Al 80% o más")
        }
    }

    func isReached(by charge: Double?) -> Bool {
        guard let charge else { return false }
        switch self {
        case .low: return charge <= 0.2
        case .high: return charge >= 0.8
        }
    }
}

@MainActor
final class SystemChargeAlerts: ObservableObject {
    typealias Subscribe = @MainActor (@escaping @MainActor () -> Void) -> (() -> Void)?

    enum Failure {
        case battery, observation
    }

    @Published private(set) var armed: SystemChargeAlert?
    @Published private(set) var authorized = false
    @Published private(set) var permissionDenied = false
    @Published private(set) var checkingPermission = false
    @Published private(set) var failure: Failure?
    @Published private(set) var inboxAvailable = false
    @Published private(set) var batteryFocusRequest: UUID?
    private var generation = UUID()
    private var localChannel = false
    private var bannerChannel = false
    private var cancelObservation: (() -> Void)?
    private var delivery: Task<Void, Never>?
    private var permissionRequest: UUID?
    private let charge: () -> Double?
    private let post: (Notice) -> Void
    private let authorization: () async -> UNAuthorizationStatus
    private let request: () async -> Void
    private let subscribe: Subscribe
    private let inboxEnabled: () -> Bool
    private let emit: (UUID, SystemChargeAlert) -> Void

    init(
        charge: @escaping () -> Double?,
        post: @escaping (Notice) -> Void,
        authorization: @escaping () async -> UNAuthorizationStatus = { await SystemNotifications.shared.authorization() },
        request: @escaping () async -> Void = { _ = await SystemNotifications.shared.requestPermission() },
        inboxEnabled: @escaping () -> Bool = { false },
        emit: @escaping (UUID, SystemChargeAlert) -> Void = { _, _ in },
        subscribe: Subscribe? = nil
    ) {
        self.charge = charge
        self.post = post
        self.authorization = authorization
        self.request = request
        self.inboxEnabled = inboxEnabled
        self.emit = emit
        self.subscribe = subscribe ?? BatteryObservation.subscribe
        self.inboxAvailable = inboxEnabled()
    }

    func refreshPermission() async {
        let id = UUID()
        permissionRequest = id
        checkingPermission = true
        refreshInboxAvailability()
        let status = await authorization()
        guard permissionRequest == id else { return }
        permissionRequest = nil
        checkingPermission = false
        updatePermission(status)
        if !authorized, armed != nil {
            bannerChannel = false
            if !localChannel { stop() }
        }
    }

    func requestPermission() async {
        guard !checkingPermission else { return }
        checkingPermission = true
        await request()
        await refreshPermission()
    }

    func arm(_ alert: SystemChargeAlert) {
        refreshInboxAvailability()
        guard authorized || inboxAvailable else { return }
        stop()
        failure = nil
        guard let current = charge() else { failure = .battery; return }
        localChannel = inboxAvailable
        bannerChannel = authorized
        armed = alert
        if alert.isReached(by: current) { reached(alert); return }
        let id = generation
        let observation = subscribe { [weak self] in
            guard let self, generation == id else { return }
            reconcile()
        }
        guard generation == id, armed != nil else { observation?(); return }
        guard let observation else { stop(); failure = .observation; return }
        cancelObservation = observation
        reconcile()
    }

    func refreshInboxAvailability() {
        inboxAvailable = inboxEnabled()
        if !inboxAvailable, armed != nil {
            localChannel = false
            if !bannerChannel { stop() }
        }
    }

    func reconcile() {
        refreshInboxAvailability()
        guard let alert = armed else { return }
        guard let current = charge() else { stop(); failure = .battery; return }
        if alert.isReached(by: current) { reached(alert) }
    }

    func focusBattery() { batteryFocusRequest = UUID() }

    func clearBatteryFocus() { batteryFocusRequest = nil }

    private func reached(_ alert: SystemChargeAlert) {
        let id = generation
        let banner = bannerChannel
        armed = nil
        cancelObservation?()
        cancelObservation = nil
        if localChannel, inboxEnabled() { emit(id, alert) }
        guard banner, generation == id else { return }
        delivery = Task { [weak self] in
            guard let self else { return }
            let status = await authorization()
            guard !Task.isCancelled, id == generation else { return }
            delivery = nil
            updatePermission(status)
            guard authorized else { return }
            post(Notice(
                id: "mac-battery-threshold",
                title: tr("Mac battery", "Bateria do Mac", "Batería del Mac"),
                body: alert.label
            ))
        }
    }

    private func updatePermission(_ status: UNAuthorizationStatus) {
        authorized = status == .authorized || status == .provisional
        permissionDenied = status == .denied
    }

    func stop() {
        generation = UUID()
        armed = nil
        cancelObservation?()
        cancelObservation = nil
        delivery?.cancel()
        delivery = nil
    }
}

private final class BatteryObservation {
    let changed: @MainActor () -> Void

    init(_ changed: @escaping @MainActor () -> Void) { self.changed = changed }

    @MainActor static func subscribe(_ changed: @escaping @MainActor () -> Void) -> (() -> Void)? {
        let context = Unmanaged.passRetained(BatteryObservation(changed))
        guard let source = IOPSNotificationCreateRunLoopSource({ raw in
            guard let raw else { return }
            let observation = Unmanaged<BatteryObservation>.fromOpaque(raw).takeUnretainedValue()
            MainActor.assumeIsolated { observation.changed() }
        }, context.toOpaque())?.takeRetainedValue() else {
            context.release()
            return nil
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        return {
            CFRunLoopSourceInvalidate(source)
            context.release()
        }
    }
}
