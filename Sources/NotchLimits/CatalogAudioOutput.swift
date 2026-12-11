import CoreAudio
import Foundation

struct CatalogOutputDevice: Identifiable {
    let id: AudioDeviceID
    let name: String
}

struct CatalogOutputState {
    var devices: [CatalogOutputDevice] = []
    var selected: AudioDeviceID?
    var canSelect = false
    var volume: Float32?
    var canAdjustVolume = false
    var muted: Bool?
    var canMute = false
}

private struct CatalogOutputControl<Value> {
    let address: AudioObjectPropertyAddress
    let value: Value
}

enum CatalogAudioOutput {
    private static let system = AudioObjectID(kAudioObjectSystemObject)
    private static let output = kAudioObjectPropertyScopeOutput
    private static let deviceAddress = address(kAudioHardwarePropertyDefaultOutputDevice)

    static func snapshot() -> CatalogOutputState {
        let devices = deviceIDs().compactMap { id -> CatalogOutputDevice? in
            let eligible = read(address(kAudioDevicePropertyDeviceCanBeDefaultDevice, scope: output), on: id, as: UInt32.zero)
            guard eligible == 1, let name = name(of: id) else { return nil }
            return CatalogOutputDevice(id: id, name: name)
        }
        var state = CatalogOutputState(devices: devices, canSelect: writable(deviceAddress, on: system))
        guard let id = defaultDevice() else { return state }
        state.selected = id
        if !devices.contains(where: { $0.id == id }), let name = name(of: id) {
            state.devices.insert(CatalogOutputDevice(id: id, name: name), at: 0)
        }
        let volumes = volumeControls(on: id)
        if !volumes.isEmpty {
            state.volume = volumes.map(\.value).max()
            state.canAdjustVolume = volumes.allSatisfy { writable($0.address, on: id) }
        }
        let mutes = muteControls(on: id)
        if !mutes.isEmpty {
            state.muted = mutes.allSatisfy { $0.value != 0 }
            state.canMute = mutes.allSatisfy { writable($0.address, on: id) }
        }
        return state
    }

    static func select(_ id: AudioDeviceID) -> Bool {
        let eligible = read(address(kAudioDevicePropertyDeviceCanBeDefaultDevice, scope: output), on: id, as: UInt32.zero)
        guard eligible == 1 else { return false }
        return write(id, at: deviceAddress, on: system)
    }

    static func setVolume(_ value: Float32, device id: AudioDeviceID) -> Bool {
        guard (0...1).contains(value), id == defaultDevice() else { return false }
        let controls = volumeControls(on: id)
        let targets = catalogVolumeTargets(controls.map(\.value), level: value)
        return write(targets, to: controls, on: id)
    }

    static func setMuted(_ value: Bool, device id: AudioDeviceID) -> Bool {
        guard id == defaultDevice() else { return false }
        let controls = muteControls(on: id)
        let targets = Array(repeating: UInt32(value ? 1 : 0), count: controls.count)
        return write(targets, to: controls, on: id)
    }

    private static func defaultDevice() -> AudioDeviceID? {
        let id = read(deviceAddress, on: system, as: AudioDeviceID(kAudioObjectUnknown))
        return id == kAudioObjectUnknown ? nil : id
    }

    private static func volumeControls(on id: AudioDeviceID) -> [CatalogOutputControl<Float32>] {
        controls(kAudioDevicePropertyVolumeScalar, on: id, as: Float32.zero) { (0...1).contains($0) }
    }

    private static func muteControls(on id: AudioDeviceID) -> [CatalogOutputControl<UInt32>] {
        controls(kAudioDevicePropertyMute, on: id, as: UInt32.zero) { $0 <= 1 }
    }

    private static func controls<Value>(_ selector: AudioObjectPropertySelector,
                                        on id: AudioDeviceID,
                                        as initial: Value,
                                        valid: (Value) -> Bool) -> [CatalogOutputControl<Value>] {
        let main = address(selector, scope: output)
        if let value = read(main, on: id, as: initial), valid(value) {
            return [CatalogOutputControl(address: main, value: value)]
        }
        let channels = address(kAudioDevicePropertyPreferredChannelsForStereo, scope: output)
        guard let pair = read(channels, on: id, as: (UInt32.zero, UInt32.zero)),
              pair.0 > 0, pair.1 > 0, pair.0 != pair.1 else { return [] }
        let controls = [pair.0, pair.1].compactMap { element -> CatalogOutputControl<Value>? in
            var channel = main
            channel.mElement = element
            guard let value = read(channel, on: id, as: initial), valid(value) else { return nil }
            return CatalogOutputControl(address: channel, value: value)
        }
        return controls.count == 2 ? controls : []
    }

    private static func deviceIDs() -> [AudioDeviceID] {
        var property = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &property, 0, nil, &size) == noErr, size > 0 else { return [] }
        let stride = UInt32(MemoryLayout<AudioDeviceID>.stride)
        var list = Array(repeating: AudioDeviceID(kAudioObjectUnknown), count: Int(size / stride))
        let status = list.withUnsafeMutableBytes { buffer in
            guard let bytes = buffer.baseAddress, size <= buffer.count else { return OSStatus(kAudioHardwareBadPropertySizeError) }
            return AudioObjectGetPropertyData(system, &property, 0, nil, &size, bytes)
        }
        guard status == noErr else { return [] }
        return Array(list.prefix(Int(size / stride)))
    }

    private static func name(of id: AudioDeviceID) -> String? {
        var property = address(kAudioObjectPropertyName)
        var result: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout.size(ofValue: result))
        let status = AudioObjectGetPropertyData(id, &property, 0, nil, &size, &result)
        guard status == noErr, let result else { return nil }
        return result.takeRetainedValue() as String
    }

    private static func address(_ selector: AudioObjectPropertySelector,
                                scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func read<Value>(_ address: AudioObjectPropertyAddress, on id: AudioObjectID, as initial: Value) -> Value? {
        var address = address
        var value = initial
        var size = UInt32(MemoryLayout<Value>.size)
        let status = withUnsafeMutableBytes(of: &value) { buffer in
            guard let bytes = buffer.baseAddress else { return OSStatus(kAudioHardwareBadPropertySizeError) }
            return AudioObjectGetPropertyData(id, &address, 0, nil, &size, bytes)
        }
        return status == noErr && size == MemoryLayout<Value>.size ? value : nil
    }

    private static func writable(_ address: AudioObjectPropertyAddress, on id: AudioObjectID) -> Bool {
        var address = address
        var canSet: DarwinBoolean = false
        return AudioObjectIsPropertySettable(id, &address, &canSet) == noErr && canSet.boolValue
    }

    private static func write<Value>(_ value: Value, at address: AudioObjectPropertyAddress, on id: AudioObjectID) -> Bool {
        guard writable(address, on: id) else { return false }
        var address = address
        return withUnsafeBytes(of: value) { buffer in
            guard let bytes = buffer.baseAddress else { return false }
            return AudioObjectSetPropertyData(id, &address, 0, nil, UInt32(buffer.count), bytes) == noErr
        }
    }

    private static func write<Value>(_ values: [Value], to controls: [CatalogOutputControl<Value>], on id: AudioObjectID) -> Bool {
        guard !controls.isEmpty, controls.allSatisfy({ writable($0.address, on: id) }) else { return false }
        for (index, control) in controls.enumerated() {
            guard id == defaultDevice(), write(values[index], at: control.address, on: id) else {
                for changed in controls.prefix(index) { _ = write(changed.value, at: changed.address, on: id) }
                return false
            }
        }
        return true
    }
}

func catalogVolumeTargets(_ channels: [Float32], level: Float32) -> [Float32] {
    // shortcut: com todos os canais zerados, o balanço anterior não pode ser inferido da saída.
    guard let peak = channels.max(), peak > 0 else { return channels.map { _ in level } }
    return channels.map { ($0 / peak) * level }
}
