import AVFAudio
import Foundation
import Testing
@testable import NotchLimits

@MainActor
@Suite("Focus utilities")
struct FocusUtilityTests {
    @Test func onlyCountdownSchedulesAWakeAndCancelledCallbacksCannotCompleteItsReplacement() async {
        var now = ContinuousClock.now
        let wake = TemporalSleep<ContinuousClock.Instant>()
        let utility = FocusUtility(now: { now }, sleep: wake.sleep)
        utility.setEnabled(true)
        utility.toggle(.stopwatch)
        await Task.yield()
        #expect(wake.requests.isEmpty)
        utility.setCountdownSeconds(1)
        utility.toggle(.countdown)
        await wake.waitForRequests(1)
        utility.reset(.countdown)
        utility.toggle(.countdown)
        await wake.waitForRequests(2)
        now += .seconds(1)
        wake.release(0)
        for _ in 0..<30 { await Task.yield() }
        #expect(!utility.countdownComplete)
        wake.release(1)
        for _ in 0..<1_000 where !utility.countdownComplete { await Task.yield() }
        #expect(utility.countdownComplete)
        #expect(utility.liveTimers.map(\.activity) == [.stopwatch])
    }
    @Test func compactPreferenceAndPayloadFollowEachIndependentSession() throws {
        var now = ContinuousClock.now
        let utility = FocusUtility(now: { now })
        utility.setEnabled(true)
        utility.setCountdownSeconds(1)
        utility.toggle(.countdown)
        utility.toggle(.stopwatch)
        let countdown = try #require(utility.liveTimers.first { $0.activity == .countdown })
        now += .milliseconds(250)
        utility.toggle(.countdown)
        let paused = try #require(utility.liveTimers.first { $0.activity == .countdown })
        #expect(paused.id == countdown.id)
        #expect(paused.state == .paused(.milliseconds(750)))
        for preference in FocusActivity.allCases {
            utility.setPreferred(preference)
            #expect(utility.compactActivity(pomodoro: true) == preference)
        }
        utility.setCountdownSeconds(20)
        utility.toggle(.countdown)
        now += .milliseconds(750)
        #expect(utility.liveTimers.map(\.activity) == [.stopwatch])
        utility.toggle(.countdown)
        let restarted = try #require(utility.liveTimers.first { $0.activity == .countdown })
        #expect(restarted.id != countdown.id)
        #expect(restarted.state == .countingDown(until: now + .seconds(20)))
        utility.setEnabled(false)
        #expect(utility.liveTimers.isEmpty)
        #expect(utility.compactActivity(pomodoro: true) == .pomodoro)
    }
    @Test func independentTimersPauseResumeAndFallBackOnCompletion() {
        var now = ContinuousClock.now
        let utility = FocusUtility(now: { now })
        utility.setEnabled(true)
        utility.setCountdownSeconds(120)
        utility.toggle(.stopwatch)
        now += .seconds(12)
        utility.toggle(.stopwatch)
        utility.toggle(.countdown)
        utility.setPreferred(.countdown)
        #expect(utility.compactActivity(pomodoro: true) == .countdown)
        now += .seconds(32)
        utility.toggle(.countdown)
        #expect(utility.seconds(.countdown) == 88)
        #expect(utility.seconds(.stopwatch) == 12)
        now += .seconds(200)
        utility.toggle(.countdown)
        utility.toggle(.stopwatch)
        now += .seconds(88)
        utility.updateDeadlines()
        #expect(utility.countdownComplete)
        #expect(utility.seconds(.stopwatch) == 100)
        #expect(utility.compactActivity(pomodoro: true) == .pomodoro)
        #expect(utility.compactActivity(pomodoro: false) == .stopwatch)
        utility.reset(.stopwatch)
        #expect(utility.compactActivity(pomodoro: false) == nil)
    }

    @Test func lateBreakDeliversOnceAndDisableClearsSession() async {
        var now = ContinuousClock.now
        var delivered = 0
        let utility = FocusUtility(now: { now }, requestBanners: { true }, notifyBreak: { delivered += 1 })
        utility.setEnabled(true)
        utility.setBreakMinutes(20)
        #expect(!utility.breakBanners)
        await utility.setBreakBanners(true)
        now += .seconds(60 * 61)
        utility.updateDeadlines()
        utility.updateDeadlines()
        #expect(utility.breakDue)
        #expect(delivered == 1)
        utility.dismissBreak()
        #expect(!utility.breakDue)
        utility.setEnabled(false)
        now += .seconds(60 * 60)
        utility.updateDeadlines()
        #expect(!utility.breakDue)
        #expect(utility.breakMinutes == nil)
        #expect(!utility.breakBanners)
    }

    @Test func playbackAndPowerAreOffUntilRequestedAndStopOnDisable() {
        var playing = false
        var awake = false
        var typing = 0
        var typingStopped = false
        let effects = FocusUtilityEffects(
            playSound: {
                playing = true
                return true
            },
            stopSound: { playing = false },
            playTyping: { typing += 1 },
            stopTyping: { typingStopped = true },
            acquireAwake: {
                awake = true
                return true
            },
            releaseAwake: { awake = false }
        )
        let utility = FocusUtility(effects: effects)
        utility.setSound(true)
        utility.setKeepAwake(true)
        utility.playTyping()
        #expect(!playing && !awake && typing == 0)
        utility.setEnabled(true)
        utility.setSound(true)
        utility.setKeepAwake(true)
        utility.setTypingEnabled(true)
        utility.playTyping()
        #expect(playing && awake && typing == 1)
        utility.setSound(false)
        utility.setKeepAwake(false)
        utility.setTypingEnabled(false)
        utility.playTyping()
        #expect(!playing && !awake && typingStopped && typing == 1)
        utility.setSound(true)
        utility.setKeepAwake(true)
        utility.setEnabled(false)
        #expect(!playing && !awake)
    }

    @Test func originalAudioDecodesWithoutStartingPlayback() throws {
        let ambient = try AVAudioPlayer(data: FocusUtilityAudio.ambient())
        let tap = try AVAudioPlayer(data: FocusUtilityAudio.tap())
        #expect(ambient.duration == 4)
        #expect(tap.duration > 0 && tap.duration < 0.05)
        #expect(!ambient.isPlaying && !tap.isPlaying)
    }

    @Test func documentRoundTripsAndRejectsOversizedChanges() throws {
        let fixture = TempDir()
        let file = URL(fileURLWithPath: fixture.path).appendingPathComponent("focus.json")
        let document = FocusUtilityDocument(file: file)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        document.load()
        #expect(document.saveNote("Prepare outline"))
        #expect(document.addTask("Review notes"))
        let task = try #require(document.tasks.first)
        document.toggleTask(task.id)
        #expect(!document.saveNote(String(repeating: "x", count: FocusUtilityDocument.noteLimit + 1)))
        let restored = FocusUtilityDocument(file: file)
        restored.load()
        #expect(restored.note == "Prepare outline")
        #expect(restored.tasks.first?.done == true)
        restored.removeTask(task.id)
        #expect(restored.tasks.isEmpty)
    }

    @Test func aMalformedDocumentIsNotOverwritten() throws {
        let fixture = TempDir()
        let file = URL(fileURLWithPath: fixture.path).appendingPathComponent("focus.json")
        let corrupt = Data("invalid".utf8)
        try corrupt.write(to: file)
        let document = FocusUtilityDocument(file: file)
        document.load()
        #expect(document.failed)
        #expect(!document.saveNote("Draft"))
        #expect(try Data(contentsOf: file) == corrupt)
    }
}
