import Darwin
import Foundation
import IOKit.ps

struct SystemCPUTicks {
    let user: UInt32
    let system: UInt32
    let idle: UInt32
    let nice: UInt32

    func utilization(since previous: Self?) -> Double? {
        guard let previous else { return nil }
        let busy = UInt64(user &- previous.user) + UInt64(system &- previous.system) + UInt64(nice &- previous.nice)
        let total = busy + UInt64(idle &- previous.idle)
        guard total > 0 else { return nil }
        return Double(busy) / Double(total)
    }
}

struct SystemBattery: Equatable {
    enum Health: Equatable {
        case good, fair, poor, service
    }

    let charge: Double?
    let charging: Bool?
    let health: Health?

    init?(_ description: [String: Any]) {
        guard description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
              description[kIOPSIsPresentKey] as? Bool == true else { return nil }
        if let current = description[kIOPSCurrentCapacityKey] as? Int,
           let capacity = description[kIOPSMaxCapacityKey] as? Int,
           capacity > 0, (0...capacity).contains(current) {
            charge = Double(current) / Double(capacity)
        } else {
            charge = nil
        }
        charging = description[kIOPSIsChargingKey] as? Bool
        health = Self.health(from: description)
    }

    private static func health(from description: [String: Any]) -> Health? {
        let condition = description[kIOPSBatteryHealthConditionKey] as? String
        if condition == kIOPSCheckBatteryValue || condition == kIOPSPermanentFailureValue { return .service }
        switch description[kIOPSBatteryHealthKey] as? String {
        case kIOPSGoodValue: return .good
        case kIOPSFairValue: return .fair
        case kIOPSPoorValue: return .poor
        default: return nil
        }
    }
}

struct SystemNetworkBytes: Equatable {
    let received: UInt64
    let sent: UInt64

    func rate(since previous: Self?, seconds: TimeInterval) -> Self? {
        guard let previous, received >= previous.received, sent >= previous.sent,
              seconds.isFinite, seconds > 0 else { return nil }
        let receivedRate = Double(received - previous.received) / seconds
        let sentRate = Double(sent - previous.sent) / seconds
        guard let received = UInt64(exactly: receivedRate.rounded()),
              let sent = UInt64(exactly: sentRate.rounded()) else { return nil }
        return Self(received: received, sent: sent)
    }
}

struct SystemByteCapacity {
    let amount: UInt64
    let total: UInt64
}

struct SystemNetworkInterface: Identifiable {
    enum Kind { case wifi, ethernet, cellular }

    let name: String
    let kind: Kind
    let totals: SystemNetworkBytes?
    let rate: SystemNetworkBytes?
    var id: String { name }
}

struct SystemUSBDevice: Identifiable {
    let id: UInt64
    let name: String?
    let vendor: UInt16?
    let product: UInt16?
}

struct SystemPower {
    enum Source { case adapter, battery, ups }

    let source: Source?
    let internalBattery: SystemBattery?
    let lowPowerMode: Bool
}

struct SystemStatus {
    enum Connection { case available, connectionRequired, unavailable }

    static let preferenceKey = "showMacSystemStatus"

    var cpu: Double?
    var gpus: [String] = []
    var memory: SystemByteCapacity?
    var volume: SystemByteCapacity?
    var power: SystemPower?
    var thermal: ProcessInfo.ThermalState?
    var usb: [SystemUSBDevice]?
    var connection: Connection?
    var wifiPowered: Bool?
    var interfaces: [SystemNetworkInterface] = []
    var capsLock: Bool?
}
