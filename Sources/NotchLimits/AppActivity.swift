import SwiftUI

@MainActor
final class AppActivity: ObservableObject {
    enum Phase { case off, tracking, paused }
    enum Suspension: Hashable { case system, display, session }
    enum Event {
        case tick
        case activate(String?)
        case suspend(Suspension)
        case resume(Suspension)
    }

    struct Sample {
        let uptime: TimeInterval
        let idle: TimeInterval
        var appID: String?
    }

    static let idleLimit: TimeInterval = 60
    static let goalDurations = [15, 25, 50]
    @Published private(set) var phase: Phase = .off
    @Published private(set) var totals: [String: TimeInterval] = [:]
    @Published private(set) var goalApp: String?
    @Published private(set) var goalMinutes = 25
    private var suspensions: Set<Suspension> = []
    private var previous: Sample?
    private var observationID: UUID?
    private var stop: (() -> Void)?
    private let sample: () -> Sample
    private let observe: (@escaping @MainActor (Event) -> Void) -> () -> Void

    init(sample: @escaping () -> Sample, observe: @escaping (@escaping @MainActor (Event) -> Void) -> () -> Void) {
        self.sample = sample
        self.observe = observe
    }

    deinit { stop?() }

    var goalSeconds: TimeInterval { goalApp.flatMap { totals[$0] } ?? 0 }

    func start() {
        guard phase != .tracking else { return }
        phase = .tracking
        previous = sample()
        let id = UUID()
        observationID = id
        stop = observe { [weak self] event in
            guard self?.observationID == id else { return }
            self?.receive(event)
        }
    }

    func pause() {
        guard phase == .tracking else { return }
        if suspensions.isEmpty { record(sample()) }
        observationID = nil
        stop?()
        stop = nil
        previous = nil
        suspensions.removeAll()
        phase = .paused
    }

    func clear() {
        totals.removeAll()
        goalApp = nil
        previous = phase == .tracking && suspensions.isEmpty ? sample() : nil
    }

    func end() {
        pause()
        phase = .off
        clear()
        goalMinutes = 25
    }

    func setGoalApp(_ appID: String?) {
        goalApp = appID.flatMap { totals[$0] == nil ? nil : $0 }
    }

    func setGoalMinutes(_ minutes: Int) {
        guard Self.goalDurations.contains(minutes) else { return }
        goalMinutes = minutes
    }

    private func receive(_ event: Event) {
        guard phase == .tracking else { return }
        switch event {
        case .tick:
            if suspensions.isEmpty { record(sample()) }
        case .activate(let appID):
            guard suspensions.isEmpty else { return }
            var next = sample()
            next.appID = appID
            record(next, activation: true)
        case .suspend(let reason):
            if suspensions.isEmpty { record(sample()) }
            suspensions.insert(reason)
            previous = nil
        case .resume(let reason):
            if suspensions.remove(reason) != nil, suspensions.isEmpty { previous = sample() }
        }
    }

    private func record(_ next: Sample, activation: Bool = false) {
        defer { previous = next }
        guard let previous, let appID = previous.appID, activation || appID == next.appID else { return }
        let elapsed = next.uptime - previous.uptime
        // shortcut: até 3 s por amostra, rever se houver uma fonte contínua de atividade.
        guard elapsed > 0, elapsed <= 3 else { return }
        guard previous.idle.isFinite, next.idle.isFinite, previous.idle >= 0, next.idle >= 0 else { return }
        let activeUntil = min(next.uptime, previous.uptime + max(0, Self.idleLimit - previous.idle))
        let resumed = next.idle < Self.idleLimit ? max(0, next.uptime - max(activeUntil, next.uptime - next.idle)) : 0
        let active = activeUntil - previous.uptime + resumed
        if active > 0 { totals[appID, default: 0] += active }
    }
}
