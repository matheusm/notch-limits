import Foundation
import Combine

@MainActor
final class FocusTimer: ObservableObject {
    typealias Sleep = (ContinuousClock.Instant) async throws -> Void

    enum Interval: String, CaseIterable {
        case focus, rest

        var choices: [Int] { self == .focus ? [15, 25, 45] : [3, 5, 10] }
        var defaultMinutes: Int { self == .focus ? 25 : 5 }
        var preferenceKey: String { "focusTimer.\(rawValue)Minutes" }
    }

    enum State: Equatable {
        case ready
        case running(Interval, ContinuousClock.Instant)
        case paused(Interval, Duration)
        case completed(Interval)
    }

    @Published private(set) var isOn: Bool
    @Published private var session: State = .ready
    @Published private var durations: [Interval: Int] = [:]
    private let defaults: UserDefaults?
    private let now: () -> ContinuousClock.Instant
    private let sleep: Sleep?
    private var sessionID: UUID?
    private var wakeTask: Task<Void, Never>?
    private static let enabledKey = "focusTimer.enabled"

    init(
        defaults: UserDefaults? = nil,
        now: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now },
        sleep: Sleep? = nil
    ) {
        self.defaults = defaults
        self.now = now
        self.sleep = sleep
        isOn = defaults?.bool(forKey: Self.enabledKey) ?? false
        for interval in Interval.allCases {
            if let minutes = defaults?.integer(forKey: interval.preferenceKey), interval.choices.contains(minutes) {
                durations[interval] = minutes
            }
        }
    }

    deinit { wakeTask?.cancel() }

    static func live(defaults: UserDefaults) -> FocusTimer {
        FocusTimer(defaults: defaults, sleep: { deadline in
            try await ContinuousClock().sleep(until: deadline, tolerance: .milliseconds(100))
        })
    }

    var state: State {
        if case .running(let interval, let deadline) = session, now() >= deadline { return .completed(interval) }
        return session
    }

    var activeInterval: Interval? {
        liveTimer?.interval
    }

    var liveTimer: FocusTimerActivity? {
        guard isOn, let sessionID else { return nil }
        switch state {
        case .running(let interval, let deadline):
            return FocusTimerActivity(id: sessionID, activity: .pomodoro, interval: interval, state: .countingDown(until: deadline))
        case .paused(let interval, let remaining):
            return FocusTimerActivity(id: sessionID, activity: .pomodoro, interval: interval, state: .paused(remaining))
        case .ready, .completed:
            return nil
        }
    }

    var isCountingDown: Bool {
        if case .running = state { return true }
        return false
    }

    var remainingSeconds: Int? {
        state == .ready ? minutes(for: .focus) * 60 : liveTimer?.seconds(at: now())
    }

    func setOn(_ on: Bool) {
        guard on != isOn else { return }
        isOn = on
        defaults?.set(on, forKey: Self.enabledKey)
        if !on { reset() }
    }

    func minutes(for interval: Interval) -> Int { durations[interval] ?? interval.defaultMinutes }

    func setMinutes(_ minutes: Int, for interval: Interval) {
        guard interval.choices.contains(minutes), self.minutes(for: interval) != minutes else { return }
        durations[interval] = minutes
        defaults?.set(minutes, forKey: interval.preferenceKey)
    }

    func start() {
        guard isOn else { return }
        finishIfDue()
        let interval: Interval
        switch state {
        case .ready, .completed(.rest): interval = .focus
        case .completed(.focus): interval = .rest
        case .running, .paused: return
        }
        sessionID = UUID()
        run(interval, for: duration(for: interval))
    }

    func pause() {
        finishIfDue()
        guard case .running(let interval, let deadline) = session else { return }
        let remaining = now().duration(to: deadline)
        cancelWake()
        session = remaining > .zero ? .paused(interval, remaining) : .completed(interval)
    }

    func resume() {
        guard case .paused(let interval, let remaining) = session else { return }
        run(interval, for: remaining)
    }

    func reset() { stopSession() }

    func stopSession() {
        cancelWake()
        sessionID = nil
        session = .ready
    }

    func finishIfDue() {
        guard case .running = session, case .completed(let interval) = state else { return }
        cancelWake()
        session = .completed(interval)
    }

    private func run(_ interval: Interval, for duration: Duration) {
        let deadline = now() + duration
        session = .running(interval, deadline)
        scheduleWake(deadline)
    }

    private func scheduleWake(_ deadline: ContinuousClock.Instant) {
        cancelWake()
        guard let sleep, let sessionID else { return }
        wakeTask = Task { [weak self] in
            do {
                try await sleep(deadline)
                guard !Task.isCancelled, let self, self.sessionID == sessionID,
                      case .running(_, deadline) = self.session else { return }
                if self.now() < deadline { self.scheduleWake(deadline) } else { self.finishIfDue() }
            } catch {
                return
            }
        }
    }

    private func cancelWake() {
        wakeTask?.cancel()
        wakeTask = nil
    }

    private func duration(for interval: Interval) -> Duration {
        .seconds(minutes(for: interval) * 60)
    }
}
