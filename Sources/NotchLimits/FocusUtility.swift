import Combine
import Foundation

enum FocusActivity: String, CaseIterable {
    case pomodoro, countdown, stopwatch

    var title: String {
        switch self {
        case .pomodoro: tr("Pomodoro", "Pomodoro", "Pomodoro")
        case .countdown: tr("Countdown", "Contagem regressiva", "Cuenta atrás")
        case .stopwatch: tr("Stopwatch", "Cronômetro", "Cronómetro")
        }
    }
}

@MainActor
final class FocusUtility: ObservableObject {
    @Published private(set) var enabled: Bool
    @Published private(set) var preferred: FocusActivity
    @Published private(set) var countdownSeconds: Int
    @Published private(set) var notesEnabled: Bool
    @Published private(set) var checklistEnabled: Bool
    @Published private(set) var typingEnabled: Bool
    @Published private(set) var soundPlaying = false
    @Published private(set) var keepAwake = false
    @Published private(set) var effectFailed = false

    @Published private(set) var breakMinutes: Int?
    @Published private(set) var breakDue = false
    @Published private(set) var breakBanners = false
    @Published private(set) var bannerDenied = false
    @Published private(set) var bannerRequest: UUID?
    @Published private var stopwatchStart: ContinuousClock.Instant?
    @Published private var stopwatchElapsed: Duration?
    @Published private var countdownEnd: ContinuousClock.Instant?
    @Published private var countdownLeft: Duration?
    private var stopwatchID: UUID?
    private var countdownID: UUID?
    private var breakDeadline: ContinuousClock.Instant?
    private var wakeTask: Task<Void, Never>?

    let document: FocusUtilityDocument
    private let defaults: UserDefaults?
    private let now: () -> ContinuousClock.Instant
    private let sleep: FocusTimer.Sleep?
    private let effects: FocusUtilityEffects
    private let requestBanners: () async -> Bool
    private let notifyBreak: () -> Void

    init(defaults: UserDefaults? = nil,
         file: URL? = nil,
         now: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now },
         sleep: FocusTimer.Sleep? = nil,
         effects: FocusUtilityEffects = FocusUtilityEffects(),
         requestBanners: @escaping () async -> Bool = { false },
         notifyBreak: @escaping () -> Void = {}) {
        self.defaults = defaults
        self.now = now
        self.sleep = sleep
        self.effects = effects
        self.requestBanners = requestBanners
        self.notifyBreak = notifyBreak
        document = FocusUtilityDocument(file: file)
        enabled = defaults?.bool(forKey: "focusUtility.enabled") ?? false
        preferred = defaults?.string(forKey: "focusUtility.compact").flatMap(FocusActivity.init(rawValue:)) ?? .pomodoro
        let seconds = defaults?.integer(forKey: "focusUtility.countdownSeconds") ?? 0
        countdownSeconds = (1...7_200).contains(seconds) ? seconds : 300
        notesEnabled = defaults?.bool(forKey: "focusUtility.notes") ?? false
        checklistEnabled = defaults?.bool(forKey: "focusUtility.checklist") ?? false
        typingEnabled = defaults?.bool(forKey: "focusUtility.typing") ?? false
    }

    deinit { wakeTask?.cancel() }

    var countdownComplete: Bool { countdownLeft == .zero && countdownEnd == nil }

    var liveTimers: [FocusTimerActivity] { [.countdown, .stopwatch].compactMap(liveTimer) }

    private func liveTimer(_ activity: FocusActivity) -> FocusTimerActivity? {
        guard enabled else { return nil }
        switch activity {
        case .pomodoro: return nil
        case .countdown:
            guard let countdownID else { return nil }
            if let countdownEnd, countdownEnd > now() {
                return FocusTimerActivity(id: countdownID, activity: activity, state: .countingDown(until: countdownEnd))
            }
            guard let countdownLeft, countdownLeft > .zero else { return nil }
            return FocusTimerActivity(id: countdownID, activity: activity, state: .paused(countdownLeft))
        case .stopwatch:
            guard let stopwatchID else { return nil }
            let elapsed = stopwatchElapsed ?? .zero
            let state: FocusTimerActivity.State = stopwatchStart.map { .countingUp(from: $0, accumulated: elapsed) }
                ?? .paused(elapsed)
            return FocusTimerActivity(id: stopwatchID, activity: activity, state: state)
        }
    }

    func compactActivity(pomodoro: Bool) -> FocusActivity? {
        let active = FocusActivity.allCases.filter { $0 == .pomodoro ? pomodoro : isActive($0) }
        return active.contains(preferred) ? preferred : active.first
    }

    func isActive(_ activity: FocusActivity) -> Bool {
        liveTimer(activity) != nil
    }

    func isRunning(_ activity: FocusActivity) -> Bool {
        switch activity {
        case .pomodoro: false
        case .countdown: countdownEnd.map { $0 > now() } ?? false
        case .stopwatch: stopwatchStart != nil
        }
    }

    func seconds(_ activity: FocusActivity) -> Int {
        if let timer = liveTimer(activity) { return timer.seconds(at: now()) }
        return activity == .countdown && countdownEnd == nil && !countdownComplete ? countdownSeconds : 0
    }

    func setEnabled(_ on: Bool) {
        enabled = on
        defaults?.set(on, forKey: "focusUtility.enabled")
        if !on { stopSession() }
    }

    func setPreferred(_ activity: FocusActivity) {
        preferred = activity
        defaults?.set(activity.rawValue, forKey: "focusUtility.compact")
    }

    func setCountdownSeconds(_ seconds: Int) {
        guard (1...7_200).contains(seconds) else { return }
        countdownSeconds = seconds
        defaults?.set(seconds, forKey: "focusUtility.countdownSeconds")
    }

    func toggle(_ activity: FocusActivity) {
        guard enabled else { return }
        switch activity {
        case .pomodoro: return
        case .countdown: toggleCountdown()
        case .stopwatch:
            if let start = stopwatchStart {
                stopwatchElapsed = (stopwatchElapsed ?? .zero) + start.duration(to: now())
                stopwatchStart = nil
            } else {
                if stopwatchID == nil { stopwatchID = UUID() }
                stopwatchStart = now()
            }
        }
    }

    func reset(_ activity: FocusActivity) {
        switch activity {
        case .pomodoro: return
        case .countdown:
            countdownID = nil
            countdownEnd = nil
            countdownLeft = nil
            scheduleWake()
        case .stopwatch:
            stopwatchID = nil
            stopwatchStart = nil
            stopwatchElapsed = nil
        }
    }

    private func toggleCountdown() {
        let instant = now()
        finishCountdown(at: instant)
        if let end = countdownEnd {
            countdownLeft = instant.duration(to: end)
            countdownEnd = nil
        } else {
            let remaining = countdownLeft == .zero ? nil : countdownLeft
            if remaining == nil { countdownID = UUID() }
            countdownEnd = instant + (remaining ?? .seconds(countdownSeconds))
            countdownLeft = nil
        }
        scheduleWake()
    }

    func setBreakMinutes(_ minutes: Int?) {
        guard minutes == nil || (enabled && [20, 45, 60].contains(minutes ?? 0)) else { return }
        breakMinutes = minutes
        breakDeadline = minutes.map { now() + .seconds($0 * 60) }
        breakDue = false
        if minutes == nil { clearBanners() }
        scheduleWake()
    }

    func dismissBreak() { breakDue = false }

    func setBreakBanners(_ on: Bool) async {
        clearBanners()
        guard on, enabled, breakMinutes != nil else { return }
        let request = UUID()
        bannerRequest = request
        let allowed = await requestBanners()
        guard bannerRequest == request else { return }
        bannerRequest = nil
        guard !Task.isCancelled else { return }
        breakBanners = allowed
        bannerDenied = !allowed
    }

    private func clearBanners() {
        bannerRequest = nil
        breakBanners = false
        bannerDenied = false
    }

    func updateDeadlines() {
        let instant = now()
        finishCountdown(at: instant)
        if let deadline = breakDeadline, let minutes = breakMinutes, instant >= deadline {
            breakDeadline = instant + .seconds(minutes * 60)
            breakDue = true
            if breakBanners { notifyBreak() }
        }
        scheduleWake()
    }

    private func finishCountdown(at instant: ContinuousClock.Instant) {
        guard let countdownEnd, instant >= countdownEnd else { return }
        countdownID = nil
        self.countdownEnd = nil
        countdownLeft = .zero
    }

    private func scheduleWake() {
        wakeTask?.cancel()
        wakeTask = nil
        guard let sleep, let deadline = [countdownEnd, breakDeadline].compactMap({ $0 }).min() else { return }
        wakeTask = Task { [weak self] in
            do {
                try await sleep(deadline)
                try Task.checkCancellation()
                self?.updateDeadlines()
            } catch {
                return
            }
        }
    }

    func setNotesEnabled(_ on: Bool) {
        notesEnabled = on
        defaults?.set(on, forKey: "focusUtility.notes")
    }

    func setChecklistEnabled(_ on: Bool) {
        checklistEnabled = on
        defaults?.set(on, forKey: "focusUtility.checklist")
    }

    func setTypingEnabled(_ on: Bool) {
        typingEnabled = on
        defaults?.set(on, forKey: "focusUtility.typing")
        if !on { effects.stopTyping() }
    }

    func playTyping() {
        if enabled && typingEnabled { effects.playTyping() }
    }

    func setSound(_ on: Bool) {
        effectFailed = false
        effects.stopSound()
        soundPlaying = on && enabled && effects.playSound()
        effectFailed = on && enabled && !soundPlaying
    }

    func setKeepAwake(_ on: Bool) {
        guard on != keepAwake else { return }
        effectFailed = false
        if on, enabled {
            keepAwake = effects.acquireAwake()
            effectFailed = !keepAwake
        } else {
            effects.releaseAwake()
            keepAwake = false
        }
    }

    func stopSession() {
        reset(.stopwatch)
        reset(.countdown)
        setBreakMinutes(nil)
        setSound(false)
        effects.stopTyping()
        setKeepAwake(false)
    }
}

extension FocusUtility {
    static func live() -> FocusUtility {
        let directory = URL(fileURLWithPath: configFile).deletingLastPathComponent()
            .appendingPathComponent("focus-utility", isDirectory: true)
        return FocusUtility(
            defaults: .standard,
            file: directory.appendingPathComponent("notebook.json"),
            sleep: { try await ContinuousClock().sleep(until: $0, tolerance: .milliseconds(100)) },
            effects: .live(),
            requestBanners: { await SystemNotifications.shared.requestPermission() },
            notifyBreak: {
                SystemNotifications.shared.post(Notice(
                    id: "focus-utility.break",
                    title: tr("Time for a break", "Hora de uma pausa", "Hora de una pausa"),
                    body: tr("Take a moment when convenient.", "Faça uma pausa quando puder.", "Tómate un momento cuando puedas.")
                ))
            }
        )
    }
}
