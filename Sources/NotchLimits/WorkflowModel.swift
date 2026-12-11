import Combine
import Foundation

enum WorkflowFeature: String, CaseIterable {
    case calendar, reminders, alerts
}

enum WorkflowAccess: Equatable {
    case needsAccess, denied, limited, granted, unavailable
}

typealias WorkflowStoreChange = @MainActor @Sendable () -> Void

struct WorkflowIO {
    var access: (WorkflowFeature) async -> WorkflowAccess
    var request: (WorkflowFeature) async throws -> Void
    var events: (DateInterval) async throws -> [WorkflowEvent]
    var reminders: () async throws -> [WorkflowReminder]
    var create: (String) async throws -> Void
    var alert: () -> Void
    var open: (URL) -> Bool
    var shortcut: (String) async -> Bool
    var calendarAccess: (() -> WorkflowAccess)?
    var observeEvents: ((@escaping WorkflowStoreChange) async -> (() -> Void))?
}

@MainActor
final class WorkflowModel: ObservableObject {
    let activity: AppActivity
    @Published private(set) var enabled: Set<WorkflowFeature>
    @Published private var reminderAccess: WorkflowAccess?
    @Published private(set) var requesting: Set<WorkflowFeature> = []
    @Published private(set) var failedRequests: Set<WorkflowFeature> = []
    @Published private(set) var reminders: [WorkflowReminder] = []
    @Published private(set) var focusShortcut: String
    @Published private(set) var creating = false
    @Published private(set) var runningFocus = false
    @Published private(set) var issue: String?
    private let io: WorkflowIO
    private let defaults: UserDefaults?
    private let now: () -> Date
    private let calendar: () -> Calendar
    private let calendarMonitor: WorkflowCalendar
    private var calendarChanges: AnyCancellable?
    private var reminderRevision = 0
    private var refreshTask: Task<Void, Never>?
    private var monitorsInBackground = false
    private var sessionActive = true

    init(
        io: WorkflowIO,
        defaults: UserDefaults? = nil,
        activity: AppActivity,
        now: @escaping () -> Date = Date.init,
        calendar: @escaping () -> Calendar = { .autoupdatingCurrent },
        calendarSleep: WorkflowCalendar.Sleep? = nil
    ) {
        self.io = io
        self.defaults = defaults
        self.activity = activity
        self.now = now
        self.calendar = calendar
        calendarMonitor = WorkflowCalendar(io: io, now: now, calendar: calendar, sleep: calendarSleep)
        enabled = Set(WorkflowFeature.allCases.filter { defaults?.bool(forKey: "workflow.\($0.rawValue)") == true })
        focusShortcut = defaults?.string(forKey: "workflow.focusShortcut") ?? ""
        updateCalendarOptions()
        calendarChanges = calendarMonitor.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
    }

    deinit { refreshTask?.cancel() }

    var access: [WorkflowFeature: WorkflowAccess] {
        var values: [WorkflowFeature: WorkflowAccess] = [:]
        values[.calendar] = calendarMonitor.presentationAccess
        values[.alerts] = calendarMonitor.alertAccess
        values[.reminders] = reminderAccess
        return values
    }

    var events: [WorkflowEvent] { calendarMonitor.presentationEvents }
    var calendarNow: Date { now() }
    var liveMeeting: WorkflowMeetingActivity? { liveMeeting(at: now()) }
    func liveMeeting(at instant: Date) -> WorkflowMeetingActivity? { calendarMonitor.liveMeeting(at: instant) }
    var calendarStatus: WorkflowCalendar.Status { calendarMonitor.status }
    var joiningMeeting: Bool { calendarMonitor.joining }
    var liveMeetingIssue: String? { calendarMonitor.liveIssue }

    func reconcileCalendarForPresentation() { calendarMonitor.reconcileForPresentation() }
    func reconcileCalendar() { calendarMonitor.reconcile() }
    func calendarContextChanged(_ context: WorkflowCalendar.Context) {
        calendarMonitor.contextChanged(context)
        switch context {
        case .sessionInactive:
            sessionActive = false
            reminderRevision += 1
            refreshTask?.cancel()
            refreshTask = nil
        case .sessionActive:
            sessionActive = true
            updateMonitoring()
        case .woke, .clockChanged: break
        }
    }
    func markLiveMeetingIssuePresented() { calendarMonitor.markIssuePresented() }
    func leaveLiveMeetingContext() { calendarMonitor.leaveIssueContext() }

    func stopMonitoring() {
        monitorsInBackground = false
        reminderRevision += 1
        refreshTask?.cancel()
        refreshTask = nil
        calendarMonitor.stop()
    }

    var visible: Bool {
        enabled.contains(.calendar) || enabled.contains(.reminders) || canRunFocus
    }

    var nextEvent: WorkflowEvent? { WorkflowAgenda.next(in: events, now: now()) }

    func hasStarted(_ event: WorkflowEvent) -> Bool { event.start < now() }

    var canRunFocus: Bool {
        !focusShortcut.isEmpty && !focusShortcut.hasPrefix("-")
    }

    var canWriteReminders: Bool {
        enabled.contains(.reminders) && access[.reminders] == .granted
    }

    func startMonitoring() {
        monitorsInBackground = true
        updateCalendarOptions()
        reconcileCalendar()
        updateMonitoring()
    }

    private func updateMonitoring() {
        guard monitorsInBackground, sessionActive else { return }
        guard enabled.contains(.reminders) else {
            refreshTask?.cancel()
            refreshTask = nil
            return
        }
        guard refreshTask == nil else { return }
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshReminders()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    func set(_ feature: WorkflowFeature, _ on: Bool) {
        if feature == .reminders { reminderRevision += 1 }
        issue = nil
        failedRequests.remove(feature)
        if on {
            enabled.insert(feature)
        } else {
            enabled.remove(feature)
            if feature == .reminders {
                reminderAccess = nil
                reminders = []
            }
        }
        defaults?.set(on, forKey: "workflow.\(feature.rawValue)")
        updateCalendarOptions()
        if monitorsInBackground, feature != .reminders { reconcileCalendar() }
        updateMonitoring()
    }

    private func updateCalendarOptions() {
        calendarMonitor.updateEnabled(calendar: enabled.contains(.calendar), alerts: enabled.contains(.alerts))
    }

    func request(_ feature: WorkflowFeature) async {
        guard enabled.contains(feature), access[feature] == .needsAccess || access[feature] == .limited,
              requesting.insert(feature).inserted else { return }
        defer { requesting.remove(feature) }
        failedRequests.remove(feature)
        do {
            try await io.request(feature)
        } catch {
            if enabled.contains(feature) { failedRequests.insert(feature) }
        }
        await refresh(feature)
    }

    func refresh() async {
        async let calendarRefresh: Void = calendarMonitor.refresh()
        await refreshReminders()
        await calendarRefresh
    }

    func refresh(_ feature: WorkflowFeature) async {
        switch feature {
        case .calendar, .alerts: await calendarMonitor.refresh()
        case .reminders: await refreshReminders()
        }
    }

    private func refreshReminders() async {
        guard sessionActive, enabled.contains(.reminders) else { return }
        reminderRevision += 1
        let attempt = reminderRevision
        let status = await io.access(.reminders)
        guard attempt == reminderRevision else { return }
        if reminderAccess != status { reminderAccess = status }
        guard status == .granted else { reminders = []; return }
        await loadReminders(attempt: attempt)
    }

    private func loadReminders(attempt: Int) async {
        do {
            let values = try await io.reminders()
            guard attempt == reminderRevision else { return }
            reminders = WorkflowAgenda.orderedReminders(values, calendar: calendar())
        } catch {
            guard attempt == reminderRevision else { return }
            reminders = []
            issue = tr("Couldn't read reminders.", "Não foi possível ler os lembretes.", "No se pudieron leer los recordatorios.")
        }
    }

    func join(_ id: WorkflowEvent.ID, permitsHandoff: () -> Bool = { true }, beforeOpening: () -> Void = {}) async {
        if let error = await calendarMonitor.join(.agenda(id), beforeOpening: beforeOpening, permitsHandoff: permitsHandoff) {
            issue = error
        }
    }

    func joinLiveMeeting(
        _ id: WorkflowMeetingActivity.ID,
        permitsHandoff: () -> Bool = { true },
        beforeOpening: () -> Void = {}
    ) async {
        _ = await calendarMonitor.join(.live(id), beforeOpening: beforeOpening, permitsHandoff: permitsHandoff)
    }

    func createReminder(_ title: String) async -> Bool {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canWriteReminders, !creating, !title.isEmpty else { return false }
        creating = true
        defer { creating = false }
        let status = await io.access(.reminders)
        guard enabled.contains(.reminders) else { return false }
        guard status == .granted else {
            reminderAccess = status
            reminders = []
            return false
        }
        do {
            try await io.create(title)
            issue = nil
            await refreshReminders()
            return true
        } catch {
            issue = tr(
                "Couldn't add to the default Reminders list.",
                "Não foi possível adicionar à lista padrão do Lembretes.",
                "No se pudo añadir a la lista predeterminada de Recordatorios."
            )
            return false
        }
    }

    func setFocusShortcut(_ name: String) {
        focusShortcut = name.trimmingCharacters(in: .whitespacesAndNewlines)
        defaults?.set(focusShortcut, forKey: "workflow.focusShortcut")
    }

    func runFocus(beforeOpening: () -> Void = {}) async -> Bool {
        guard canRunFocus, !runningFocus else { return false }
        runningFocus = true
        defer { runningFocus = false }
        beforeOpening()
        let ran = await io.shortcut(focusShortcut)
        issue = ran ? nil : tr(
            "Couldn't run the Focus shortcut. Check its name in Shortcuts.",
            "Não foi possível executar o atalho de Foco. Confira o nome no app Atalhos.",
            "No se pudo ejecutar el atajo de Concentración. Comprueba su nombre en Atajos."
        )
        return ran
    }
}
