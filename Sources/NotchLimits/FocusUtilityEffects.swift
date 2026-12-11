import AVFAudio
import Foundation
import IOKit.pwr_mgt

struct FocusUtilityEffects {
    var playSound: () -> Bool = { false }
    var stopSound: () -> Void = {}
    var playTyping: () -> Void = {}
    var stopTyping: () -> Void = {}
    var acquireAwake: () -> Bool = { false }
    var releaseAwake: () -> Void = {}

    static func live() -> Self {
        let system = FocusUtilitySystemEffects()
        return Self(
            playSound: system.playSound,
            stopSound: system.stopSound,
            playTyping: system.playTyping,
            stopTyping: system.stopTyping,
            acquireAwake: system.acquireAwake,
            releaseAwake: system.releaseAwake
        )
    }
}

private final class FocusUtilitySystemEffects {
    private var sound: AVAudioPlayer?
    private var typing: AVAudioPlayer?
    private var assertion: IOPMAssertionID?

    deinit { releaseAwake() }

    func acquireAwake() -> Bool {
        var id = IOPMAssertionID(0)
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Notch Limits: Keep Awake" as CFString,
            &id
        )
        guard result == kIOReturnSuccess else { return false }
        assertion = id
        return true
    }

    func releaseAwake() {
        if let assertion { IOPMAssertionRelease(assertion) }
        assertion = nil
    }

    func playSound() -> Bool {
        sound = try? AVAudioPlayer(data: FocusUtilityAudio.ambient())
        sound?.numberOfLoops = -1
        return sound?.play() == true
    }

    func stopSound() {
        sound?.stop()
        sound = nil
    }

    func playTyping() {
        if typing == nil { typing = try? AVAudioPlayer(data: FocusUtilityAudio.tap()) }
        typing?.currentTime = 0
        typing?.play()
    }

    func stopTyping() {
        typing?.stop()
        typing = nil
    }
}

enum FocusUtilityAudio {
    private static let sampleRate = 22_050

    static func ambient() -> Data {
        let count = sampleRate * 4
        var seed: UInt32 = 714_379
        var tone = 0.0
        return wave(count: count) { index in
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let noise = Double(seed >> 16) / 32_768 - 1
            tone += 0.08 * (noise - tone)
            let fade = min(1, Double(min(index, count - index - 1)) / 1_024)
            return tone * fade * 0.13
        }
    }

    static func tap() -> Data {
        wave(count: sampleRate / 30) { index in
            let time = Double(index) / Double(sampleRate)
            return sin(2 * .pi * 720 * time) * exp(-time * 190) * 0.12
        }
    }

    private static func wave(count: Int, sample: (Int) -> Double) -> Data {
        var data = Data("RIFF".utf8)
        let bytes = UInt32(count * 2)
        append(36 + bytes, to: &data)
        data.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16), to: &data)
        append(UInt16(1), to: &data)
        append(UInt16(1), to: &data)
        append(UInt32(sampleRate), to: &data)
        append(UInt32(sampleRate * 2), to: &data)
        append(UInt16(2), to: &data)
        append(UInt16(16), to: &data)
        data.append(contentsOf: "data".utf8)
        append(bytes, to: &data)
        for index in 0..<count { append(Int16(sample(index) * Double(Int16.max)), to: &data) }
        return data
    }

    private static func append<Value: FixedWidthInteger>(_ value: Value, to data: inout Data) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }
}
