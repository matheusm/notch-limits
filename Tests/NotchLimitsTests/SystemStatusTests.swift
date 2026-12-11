import IOKit.ps
import Testing
@testable import NotchLimits

struct SystemStatusTests {
    @Test func cpuRequiresTwoDistinctSamples() {
        let before = SystemCPUTicks(user: 100, system: 50, idle: 200, nice: 0)
        let after = SystemCPUTicks(user: 125, system: 65, idle: 256, nice: 4)
        #expect(before.utilization(since: nil) == nil)
        #expect(before.utilization(since: before) == nil)
        #expect(after.utilization(since: before) == 0.44)
    }

    @Test func cpuCounterWrapIsHandled() {
        let before = SystemCPUTicks(user: .max, system: 0, idle: 10, nice: 0)
        let after = SystemCPUTicks(user: 1, system: 0, idle: 12, nice: 0)
        #expect(after.utilization(since: before) == 0.5)
    }

    @Test func batteryIgnoresAbsentAndNonInternalSources() {
        let storage: [String: Any] = [
            kIOPSTypeKey: kIOPSUPSType,
            kIOPSIsPresentKey: true,
            kIOPSCurrentCapacityKey: 55,
            kIOPSMaxCapacityKey: 100,
        ]
        #expect(SystemBattery(storage) == nil)
        var internalBattery = storage
        internalBattery[kIOPSTypeKey] = kIOPSInternalBatteryType
        internalBattery[kIOPSIsPresentKey] = false
        #expect(SystemBattery(internalBattery) == nil)
        internalBattery[kIOPSIsPresentKey] = true
        internalBattery[kIOPSMaxCapacityKey] = 0
        #expect(SystemBattery(internalBattery)?.charge == nil)
        internalBattery[kIOPSMaxCapacityKey] = 110
        internalBattery[kIOPSIsChargingKey] = true
        internalBattery[kIOPSBatteryHealthKey] = kIOPSGoodValue
        #expect(SystemBattery(internalBattery)?.charge == 0.5)
        #expect(SystemBattery(internalBattery)?.charging == true)
        #expect(SystemBattery(internalBattery)?.health == .good)
    }

    @Test func networkRatesAreScopedToAnInterfaceAndHandleCounterReset() {
        let before = SystemNetworkBytes(received: 12_000, sent: 4_000)
        let after = SystemNetworkBytes(received: 18_000, sent: 5_000)
        #expect(after.rate(since: before, seconds: 2) == SystemNetworkBytes(received: 3_000, sent: 500))
        #expect(after.rate(since: nil, seconds: 2) == nil)
        #expect(after.rate(since: before, seconds: 0) == nil)
        #expect(before.rate(since: after, seconds: 1) == nil)
    }
}

extension SystemStatusTests {
    @Test func batteryAlertOnlyTriggersForItsOwnThreshold() {
        #expect(SystemChargeAlert.low.isReached(by: 0.2))
        #expect(!SystemChargeAlert.low.isReached(by: 0.21))
        #expect(SystemChargeAlert.high.isReached(by: 0.8))
        #expect(!SystemChargeAlert.high.isReached(by: 0.79))
        #expect(!SystemChargeAlert.high.isReached(by: nil))
    }
}
