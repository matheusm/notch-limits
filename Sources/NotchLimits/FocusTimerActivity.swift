import Foundation

struct FocusTimerActivity: Equatable, Identifiable {
    enum State: Equatable {
        case countingDown(until: ContinuousClock.Instant)
        case countingUp(from: ContinuousClock.Instant, accumulated: Duration)
        case paused(Duration)
    }

    let id: UUID
    let activity: FocusActivity
    var interval: FocusTimer.Interval?
    let state: State

    var isPaused: Bool {
        if case .paused = state { return true }
        return false
    }

    func seconds(at now: ContinuousClock.Instant = ContinuousClock.now) -> Int {
        let duration: Duration
        switch state {
        case .countingDown(let deadline): duration = max(.zero, now.duration(to: deadline))
        case .countingUp(let start, let accumulated): duration = accumulated + max(.zero, start.duration(to: now))
        case .paused(let saved): duration = saved
        }
        let parts = duration.components
        return Int(parts.seconds) + (activity != .stopwatch && parts.attoseconds > 0 ? 1 : 0)
    }
}
