import Combine
import Foundation

@MainActor
final class WorkflowCalendar: ObservableObject {
    enum Status: Equatable {
        case checking, loading, ready, unavailable
    }

    enum Context {
        case woke, clockChanged, sessionActive, sessionInactive
    }

    typealias Sleep = (TimeInterval) async throws -> Void

    @Published private(set) var access: WorkflowAccess?
    @Published private(set) var alertAccess: WorkflowAccess?
    @Published private(set) var status: Status = .checking
    @Published private(set) var events: [WorkflowEvent] = []
    @Published private var meeting: WorkflowMeetingActivity?
    @Published private var checkingPresentation = false
    @Published private(set) var joining = false
    @Published private(set) var liveIssue: String?
    private var issuePresented = false

    private let io: WorkflowIO
    private let now: () -> Date
    private let calendar: () -> Calendar
    private let sleep: Sleep?
    private var enabled = false
    private var alertsEnabled = false
    private var active = true
    private var generation = 0
    private var alertRevision = 0
    private var sentAlerts: [String: Date] = [:]
    private var snapshot: (window: DateInterval, events: [WorkflowEvent])?
    private var observer: (() -> Void)?
    private var observationID: UUID?
    private var refreshTask: Task<Void, Never>?
    private var alertTask: Task<Void, Never>?
    private var wakeTask: Task<Void, Never>?
    private var wakeDate: Date?
    private var fetching = false
    private var contextReload = false

    init(io: WorkflowIO, now: @escaping () -> Date, calendar: @escaping () -> Calendar, sleep: Sleep?) {
        self.io = io
        self.now = now
        self.calendar = calendar
        self.sleep = sleep
    }

    deinit {
        wakeTask?.cancel()
        refreshTask?.cancel()
        alertTask?.cancel()
        observer?()
    }

    func updateEnabled(calendar on: Bool, alerts: Bool) {
        if alertsEnabled != alerts {
            alertRevision += 1
            alertsEnabled = alerts
            if !alerts {
                alertTask?.cancel()
                alertAccess = nil
            }
        }
        guard enabled != on else { return }
        enabled = on
        if !on { purge(access: nil) }
    }

    func reconcile() {
        guard enabled, active else { return }
        if let permission = io.calendarAccess?() {
            guard permission == .granted else { purge(access: permission); return }
        } else if refreshTask == nil {
            clearPublication()
            setStatus(.checking)
        }
        if let snapshot, snapshot.window != queryWindow() { invalidate() }
        startRefresh()
    }

    func refresh() async {
        reconcile()
        await refreshTask?.value
        await alertTask?.value
    }

    func contextChanged(_ context: Context) {
        switch context {
        case .sessionInactive:
            guard active else { return }
            active = false
            generation += 1
            setStatus(.checking)
            clearPublication()
        case .sessionActive:
            active = true
            reconcile()
        case .woke:
            reconcileForPresentation()
        case .clockChanged:
            guard enabled, !contextReload else { return }
            contextReload = true
            invalidate()
            reconcile()
        }
    }

    func stop() {
        enabled = false
        purge(access: nil)
    }

    private func startRefresh() {
        guard refreshTask == nil else { return }
        refreshTask = Task { [weak self] in
            await self?.drainRefresh()
        }
    }

    private func drainRefresh() async {
        defer {
            refreshTask = nil
            contextReload = false
        }
        while enabled && active && !Task.isCancelled {
            let attempt = generation
            await refresh(attempt)
            if attempt == generation { return }
        }
    }

    private func refresh(_ attempt: Int) async {
        let permission: WorkflowAccess
        if let readAccess = io.calendarAccess {
            permission = readAccess()
        } else {
            permission = await io.access(.calendar)
        }
        guard valid(attempt) else { return }
        guard permission == .granted else { purge(access: permission); return }
        if access != permission { access = permission }
        if checkingPresentation { checkingPresentation = false }
        let window = queryWindow()
        if snapshot?.window != window {
            setStatus(.loading)
            guard await observe(attempt) else { return }
            await fetch(window, attempt: attempt)
        }
        guard valid(attempt), let snapshot, accessStillGranted() else { return }
        guard snapshot.window == queryWindow() else { invalidate(); return }
        let instant = now()
        let visible = WorkflowAgenda.visible(snapshot.events, now: instant, until: snapshot.window.end)
        if events != visible { events = visible }
        setStatus(.ready)
        updateMeeting(now: instant)
        scheduleWake(WorkflowAgenda.nextBoundary(in: visible, now: instant, calendar: calendar()))
        scheduleAlerts(attempt)
    }

    private func observe(_ attempt: Int) async -> Bool {
        guard observer == nil, let observeEvents = io.observeEvents else { return valid(attempt) }
        let id = UUID()
        observationID = id
        let cancel = await observeEvents { [weak self] in
            guard let self, self.observationID == id else { return }
            self.storeChanged()
        }
        guard observationID == id, enabled else {
            cancel()
            return false
        }
        observer = cancel
        return valid(attempt)
    }

    private func storeChanged() {
        if snapshot != nil || fetching { invalidate() }
        reconcile()
    }

    private func fetch(_ window: DateInterval, attempt: Int) async {
        fetching = true
        defer { fetching = false }
        do {
            let values = try await io.events(window)
            guard await acceptsFetch(attempt) else { return }
            snapshot = (window, values)
        } catch {
            guard await acceptsFetch(attempt) else { return }
            setStatus(.unavailable)
            scheduleWake(WorkflowAgenda.nextMidnight(now: now(), calendar: calendar()))
        }
    }

    private func acceptsFetch(_ attempt: Int) async -> Bool {
        guard valid(attempt) else { return false }
        if io.calendarAccess == nil {
            let permission = await io.access(.calendar)
            guard valid(attempt) else { return false }
            guard permission == .granted else { purge(access: permission); return false }
        }
        return accessStillGranted()
    }

    private func queryWindow() -> DateInterval { WorkflowAgenda.queryWindow(now: now(), calendar: calendar()) }

    private func valid(_ attempt: Int) -> Bool { enabled && active && generation == attempt && !Task.isCancelled }

    private func accessStillGranted() -> Bool {
        guard let permission = io.calendarAccess?(), permission != .granted else { return true }
        purge(access: permission)
        return false
    }

    private func invalidate() {
        generation += 1
        snapshot = nil
        setStatus(.loading)
        clearPublication()
    }

    private func purge(access permission: WorkflowAccess?) {
        if access != permission || snapshot != nil || observationID != nil { generation += 1 }
        snapshot = nil
        if checkingPresentation { checkingPresentation = false }
        contextReload = false
        observationID = nil
        observer?()
        observer = nil
        if access != permission { access = permission }
        if alertAccess != nil { alertAccess = nil }
        setStatus(permission == nil ? .checking : .unavailable)
        clearPublication()
    }

    private func setStatus(_ value: Status) {
        if status != value { status = value }
    }

    private func clearPublication() {
        if !events.isEmpty { events = [] }
        if meeting != nil { meeting = nil }
        wakeTask?.cancel()
        wakeTask = nil
        wakeDate = nil
        alertTask?.cancel()
        alertTask = nil
    }

    private func updateMeeting(now instant: Date) {
        let value = WorkflowAgenda.liveMeeting(in: events, now: instant, canJoin: !joining)
        if meeting != value { meeting = value }
    }

    private func scheduleWake(_ date: Date) {
        guard let sleep, wakeDate != date else { return }
        wakeTask?.cancel()
        wakeDate = date
        let delay = max(0, date.timeIntervalSince(now()))
        wakeTask = Task { [weak self] in
            do {
                try await sleep(delay)
                guard !Task.isCancelled, let self, self.wakeDate == date else { return }
                self.wakeDate = nil
                self.reconcile()
            } catch {
                return
            }
        }
    }
}

extension WorkflowCalendar {
    var presentationAccess: WorkflowAccess? { checkingPresentation ? nil : access }
    var presentationEvents: [WorkflowEvent] { checkingPresentation ? [] : events }

    func liveMeeting(at instant: Date) -> WorkflowMeetingActivity? {
        guard active, presentationAccess == .granted, status == .ready, let snapshot else { return nil }
        return WorkflowAgenda.liveMeeting(in: snapshot.events, now: instant, canJoin: !joining)
    }

    func reconcileForPresentation() {
        guard enabled, active else { return }
        if io.calendarAccess == nil, !checkingPresentation {
            checkingPresentation = true
            generation += 1
        }
        reconcile()
    }

    private func scheduleAlerts(_ attempt: Int) {
        guard alertsEnabled else { return }
        alertTask?.cancel()
        alertTask = Task { [weak self] in
            await self?.refreshAlerts(attempt)
        }
    }

    private func refreshAlerts(_ attempt: Int) async {
        guard alertsEnabled else { return }
        let revision = alertRevision
        let permission = await io.access(.alerts)
        guard valid(attempt), accessStillGranted(), alertsEnabled, revision == alertRevision else { return }
        if alertAccess != permission { alertAccess = permission }
        guard permission == .granted else { return }
        let instant = now()
        sentAlerts = sentAlerts.filter { $0.value > instant.addingTimeInterval(-86_400) }
        let limit = instant.addingTimeInterval(WorkflowAgenda.meetingLead)
        for event in events where !event.allDay && event.start > instant && event.start <= limit {
            guard event.joinURL != nil, sentAlerts[event.id] == nil else { continue }
            sentAlerts[event.id] = event.start
            io.alert()
        }
    }
}

extension WorkflowCalendar {
    enum JoinTarget {
        case agenda(String), live(String)
    }

    func join(_ target: JoinTarget, beforeOpening: () -> Void, permitsHandoff: () -> Bool = { true }) async -> String? {
        guard !joining, permitsHandoff() else { return nil }
        if case .live = target {
            liveIssue = nil
            issuePresented = false
        }
        let error = await openMeeting(target, beforeOpening: beforeOpening, permitsHandoff: permitsHandoff)
        if case .live = target {
            liveIssue = error
            return nil
        }
        return error
    }

    private func openMeeting(_ target: JoinTarget, beforeOpening: () -> Void, permitsHandoff: () -> Bool) async -> String? {
        guard enabled, active, presentationAccess == .granted, snapshot?.window == queryWindow() else { return Self.staleLink }
        let attempt = generation
        joining = true
        updateMeeting(now: now())
        defer {
            joining = false
            if meeting != nil { updateMeeting(now: now()) }
        }
        let permission = await io.access(.calendar)
        let sameContext = valid(attempt)
        // A permissão vigente vale para todos os painéis, mesmo quando a abertura de origem já mudou.
        let authorized = enabled && active && accessStillGranted()
        if sameContext, io.calendarAccess == nil, permission != .granted { purge(access: permission) }
        guard permitsHandoff() else { return nil }
        guard sameContext, authorized, permission == .granted, let url = joinURL(target) else { return Self.staleLink }
        beforeOpening()
        guard valid(attempt), accessStillGranted(), joinURL(target) == url else { return Self.staleLink }
        return io.open(url) ? nil : tr(
            "Couldn't open the meeting link.", "Não foi possível abrir o link da reunião.", "No se pudo abrir el enlace."
        )
    }

    private func joinURL(_ target: JoinTarget) -> URL? {
        guard snapshot?.window == queryWindow() else { return nil }
        let instant = now()
        let event: WorkflowEvent?
        switch target {
        case .agenda(let id):
            event = events.first { $0.id == id }
        case .live(let id):
            guard let current = WorkflowAgenda.liveEvent(in: events, now: instant),
                  current.liveID == id else { return nil }
            event = current
        }
        guard let event, !event.allDay, event.end > instant else { return nil }
        return WorkflowAgenda.meetingURL(event.joinURL)
    }

    private static var staleLink: String {
        tr("This meeting is no longer available.", "Esta reunião não está mais disponível.", "Esta reunión ya no está disponible.")
    }

    func markIssuePresented() {
        issuePresented = liveIssue != nil
    }

    func leaveIssueContext() {
        guard issuePresented else { return }
        liveIssue = nil
        issuePresented = false
    }
}
