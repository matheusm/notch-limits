import CoreAudio

@MainActor
struct InputMute {
    struct State: Equatable {
        let device: AudioDeviceID
        let muted: Bool
        let canSet: Bool
    }

    let read: () -> State?
    let write: (AudioDeviceID, Bool) -> Bool

    func setMuted(_ muted: Bool, expected: State) -> Bool {
        guard let current = read(), current.device == expected.device, current.canSet else { return false }
        return current.muted == muted || write(current.device, muted)
    }

    static let live = Self(read: readState, write: writeMute)

    private static var muteAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    private static func readState() -> State? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let system = AudioObjectID(kAudioObjectSystemObject)
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &device) == noErr,
              device != kAudioObjectUnknown else { return nil }

        address = muteAddress
        var value: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return nil }
        var settable = DarwinBoolean(false)
        let canSet = AudioObjectIsPropertySettable(device, &address, &settable) == noErr && settable.boolValue
        return State(device: device, muted: value != 0, canSet: canSet)
    }

    private static func writeMute(_ device: AudioDeviceID, _ muted: Bool) -> Bool {
        var address = muteAddress
        var value: UInt32 = muted ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectSetPropertyData(device, &address, 0, nil, size, &value) == noErr
    }
}
