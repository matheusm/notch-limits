import CoreGraphics
import CoreWLAN
import Darwin
import Foundation
import IOKit
import IOKit.ps
import IOKit.usb
import Metal
import Network

actor SystemStatusSampler {
    private var previousCPU: SystemCPUTicks?
    private var previousTraffic: [String: SystemNetworkBytes] = [:]
    private var previousTime: TimeInterval?
    private lazy var gpus = MTLCopyAllDevices().map(\.name)

    func sample(path: NWPath?) -> SystemStatus {
        let cpu = Self.cpuTicks()
        let process = ProcessInfo.processInfo
        var status = SystemStatus()
        status.cpu = cpu?.utilization(since: previousCPU)
        previousCPU = cpu
        status.gpus = gpus
        status.memory = Self.memory(total: process.physicalMemory)
        status.volume = Self.volume()
        status.power = Self.power(lowPowerMode: process.isLowPowerModeEnabled)
        status.thermal = process.thermalState
        status.usb = Self.usbDevices()
        status.connection = path.map(Self.connection)
        status.wifiPowered = CWWiFiClient.shared().interface()?.powerOn()
        status.interfaces = traffic(path: path, now: process.systemUptime)
        status.capsLock = CGEventSource.flagsState(.combinedSessionState).contains(.maskAlphaShift)
        return status
    }

    private static func cpuTicks() -> SystemCPUTicks? {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var load = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: load) / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &load) { info in
            info.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let (user, system, idle, nice) = load.cpu_ticks
        return SystemCPUTicks(user: user, system: system, idle: idle, nice: nice)
    }

    private static func memory(total: UInt64) -> SystemByteCapacity? {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var info = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { stats in
            stats.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS, total > 0 else { return nil }
        let pages = UInt64(info.active_count) + UInt64(info.wire_count) + UInt64(info.compressor_page_count)
        return SystemByteCapacity(amount: min(total, pages * UInt64(vm_kernel_page_size)), total: total)
    }

    private static func volume() -> SystemByteCapacity? {
        var stats = statfs()
        guard statfs(NSHomeDirectory(), &stats) == 0, stats.f_bsize > 0, stats.f_blocks > 0,
              stats.f_bavail <= stats.f_blocks else { return nil }
        return SystemByteCapacity(
            amount: stats.f_bavail * UInt64(stats.f_bsize), total: stats.f_blocks * UInt64(stats.f_bsize)
        )
    }

    static func power(lowPowerMode: Bool) -> SystemPower? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        let battery = sources.lazy.compactMap { source -> SystemBattery? in
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any]
            else { return nil }
            return SystemBattery(description)
        }.first
        let source: SystemPower.Source?
        switch IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? {
        case kIOPMACPowerKey: source = .adapter
        case kIOPMBatteryPowerKey: source = .battery
        case kIOPMUPSPowerKey: source = .ups
        default: source = nil
        }
        return SystemPower(source: source, internalBattery: battery, lowPowerMode: lowPowerMode)
    }

    private static func usbDevices() -> [SystemUSBDevice]? {
        var iterator: io_iterator_t = 0
        let result = IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(kIOUSBHostDeviceClassName), &iterator)
        guard result == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var devices: [SystemUSBDevice] = []
        while case let device = IOIteratorNext(iterator), device != 0 {
            defer { IOObjectRelease(device) }
            var id: UInt64 = 0
            guard IORegistryEntryGetRegistryEntryID(device, &id) == KERN_SUCCESS else { continue }
            devices.append(SystemUSBDevice(
                id: id,
                name: usbProperty(device, kUSBHostDevicePropertyProductString) as? String,
                vendor: (usbProperty(device, kUSBHostMatchingPropertyVendorID) as? NSNumber)?.uint16Value,
                product: (usbProperty(device, kUSBHostMatchingPropertyProductID) as? NSNumber)?.uint16Value
            ))
        }
        return devices.sorted { $0.id < $1.id }
    }

    private static func usbProperty(_ device: io_service_t, _ key: String) -> CFTypeRef? {
        IORegistryEntryCreateCFProperty(device, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    private static func connection(_ path: NWPath) -> SystemStatus.Connection {
        switch path.status {
        case .satisfied: return .available
        case .requiresConnection: return .connectionRequired
        default: return .unavailable
        }
    }

    private func traffic(path: NWPath?, now: TimeInterval) -> [SystemNetworkInterface] {
        let seconds = previousTime.map { now - $0 } ?? 0
        var current: [String: SystemNetworkBytes] = [:]
        let interfaces = (path?.availableInterfaces ?? []).compactMap { interface -> SystemNetworkInterface? in
            let kind: SystemNetworkInterface.Kind
            switch interface.type {
            case .wifi: kind = .wifi
            case .wiredEthernet: kind = .ethernet
            case .cellular: kind = .cellular
            default: return nil
            }
            let totals = Self.bytes(for: interface.name)
            current[interface.name] = totals
            let rate = totals?.rate(since: previousTraffic[interface.name], seconds: seconds)
            return SystemNetworkInterface(name: interface.name, kind: kind, totals: totals, rate: rate)
        }
        previousTraffic = current
        previousTime = now
        return interfaces.sorted { $0.name < $1.name }
    }

    private static func bytes(for name: String) -> SystemNetworkBytes? {
        let index = if_nametoindex(name)
        guard index > 0, let signedIndex = Int32(exactly: index) else { return nil }
        var mib = [CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, signedIndex, IFDATA_GENERAL]
        var data = ifmibdata()
        var size = MemoryLayout.size(ofValue: data)
        let result = sysctl(&mib, u_int(mib.count), &data, &size, nil, 0)
        guard result == 0, size == MemoryLayout.size(ofValue: data) else { return nil }
        return SystemNetworkBytes(received: data.ifmd_data.ifi_ibytes, sent: data.ifmd_data.ifi_obytes)
    }
}
