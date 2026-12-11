import Foundation
import Combine
import Testing
@testable import NotchLimits

@MainActor
@Suite("Focus timer")
struct FocusTimerTests {
    @Test func deadlinePublishesCompletionWithoutAView() async {
        var now = ContinuousClock.now
        let wake = TemporalSleep<ContinuousClock.Instant>()
        let timer = FocusTimer(now: { now }, sleep: wake.sleep)
        timer.setOn(true)
        var changes = 0
        let subscription = timer.objectWillChange.sink { changes += 1 }
        defer { withExtendedLifetime(subscription) {} }
        timer.start()
        await wake.waitForRequests(1)
        now += .seconds(1_600)
        wake.release(0)
        for _ in 0..<100 where changes < 2 { await Task.yield() }
        #expect(changes == 2)
        #expect(timer.liveTimer == nil)
        timer.finishIfDue()
        #expect(changes == 2)
        timer.start()
        #expect(timer.liveTimer?.interval == .rest)
        await wake.waitForRequests(2)
        timer.stopSession()
        wake.release(1)
    }

    @Test func pauseAndImmediateResumeKeepIdentityAndIgnoreCancelledWake() async {
        var now = ContinuousClock.now
        let wake = TemporalSleep<ContinuousClock.Instant>()
        let timer = FocusTimer(now: { now }, sleep: wake.sleep)
        timer.setOn(true)
        timer.start()
        let id = timer.liveTimer?.id
        await wake.waitForRequests(1)
        timer.pause()
        #expect(timer.liveTimer?.state == .paused(.seconds(1_500)))
        timer.resume()
        #expect(timer.liveTimer?.id == id)
        await wake.waitForRequests(2)
        var changes = 0
        let subscription = timer.objectWillChange.sink { changes += 1 }
        defer { withExtendedLifetime(subscription) {} }
        now += .seconds(1_500)
        wake.release(0)
        for _ in 0..<30 { await Task.yield() }
        #expect(changes == 0)
        timer.finishIfDue()
        #expect(changes == 1)
        timer.reset()
        wake.release(1)
        #expect(timer.liveTimer == nil)
    }
    @Test func compactPanelFollowsActiveAndPausedIntervals() {
        var now = ContinuousClock.now
        let timer = FocusTimer(now: { now })
        timer.setOn(true)
        #expect(timer.activeInterval == nil)
        timer.start()
        #expect(timer.activeInterval == .focus)
        timer.pause()
        #expect(timer.activeInterval == .focus)
        timer.resume()
        now += .seconds(25 * 60)
        #expect(timer.activeInterval == nil)
        timer.start()
        #expect(timer.activeInterval == .rest)
        timer.reset()
        #expect(timer.activeInterval == nil)
        timer.start()
        timer.setOn(false)
        #expect(timer.activeInterval == nil)
    }

    @Test func timerIsOffByDefaultAndIgnoresStart() {
        let timer = FocusTimer()
        #expect(!timer.isOn)
        #expect(timer.minutes(for: .focus) == 25)
        #expect(timer.minutes(for: .rest) == 5)
        timer.start()
        #expect(timer.state == .ready)
    }

    @Test func delayedReadsUseTheDeadlineAndWaitForAnExplicitBreak() {
        var now = ContinuousClock.now
        let timer = FocusTimer(now: { now })
        timer.setOn(true)
        timer.start()

        now += .seconds(91)
        #expect(timer.remainingSeconds == 1_409)
        now += .seconds(1_409)
        #expect(timer.state == .completed(.focus))
        now += .seconds(8 * 60 * 60)
        timer.pause()
        #expect(timer.state == .completed(.focus))
        #expect(timer.remainingSeconds == nil)

        timer.start()
        #expect(timer.state == .running(.rest, now + .seconds(300)))
        #expect(timer.remainingSeconds == 300)
        now += .seconds(301)
        #expect(timer.state == .completed(.rest))
        timer.start()
        #expect(timer.state == .running(.focus, now + .seconds(1_500)))
    }

    @Test func pauseFreezesTheExactRemainderAndResetReturnsToFocus() {
        var now = ContinuousClock.now
        let timer = FocusTimer(now: { now })
        timer.setOn(true)
        timer.start()
        now += .milliseconds(600)
        timer.pause()
        #expect(timer.state == .paused(.focus, .milliseconds(1_499_400)))
        #expect(timer.remainingSeconds == 1_500)
        now += .seconds(3_600)
        #expect(timer.remainingSeconds == 1_500)

        timer.setMinutes(15, for: .focus)
        timer.resume()
        #expect(timer.state == .running(.focus, now + .milliseconds(1_499_400)))
        now += .milliseconds(1_499_399)
        #expect(timer.remainingSeconds == 1)
        now += .milliseconds(1)
        #expect(timer.state == .completed(.focus))
        timer.reset()
        #expect(timer.state == .ready)
        #expect(timer.remainingSeconds == 900)
    }

    @Test func preferencesAreBoundedAndAPreviousRunIsNeverRestored() {
        let suite = "notch-limits-focus-tests-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let timer = FocusTimer(defaults: defaults)
        timer.setMinutes(1_000, for: .focus)
        #expect(timer.minutes(for: .focus) == 25)
        timer.setMinutes(45, for: .focus)
        timer.setMinutes(3, for: .rest)
        timer.setOn(true)
        timer.start()

        let reopened = FocusTimer(defaults: defaults)
        #expect(reopened.isOn)
        #expect(reopened.minutes(for: .focus) == 45)
        #expect(reopened.minutes(for: .rest) == 3)
        #expect(reopened.state == .ready)

        timer.setOn(false)
        #expect(!timer.isOn)
        #expect(timer.state == .ready)
        #expect(!FocusTimer(defaults: defaults).isOn)
        timer.setOn(true)
        #expect(timer.state == .ready)
        #expect(timer.remainingSeconds == 2_700)
    }
}

@MainActor
final class TemporalSleep<Deadline> {
    private(set) var requests: [Deadline] = []
    private var waits: [Int: CheckedContinuation<Void, Never>] = [:]

    func sleep(_ deadline: Deadline) async {
        await withCheckedContinuation { continuation in
            waits[requests.count] = continuation
            requests.append(deadline)
        }
    }

    func waitForRequests(_ count: Int) async {
        for _ in 0..<1_000 where requests.count < count { await Task.yield() }
        #expect(requests.count >= count)
    }

    func release(_ index: Int) { waits.removeValue(forKey: index)?.resume() }
}
