import AppKit
import EventKit
import UserNotifications

private actor WorkflowEventKit {
    private lazy var store = EKEventStore()

    func request(_ entity: EKEntityType) async throws {
        switch entity {
        case .event: _ = try await store.requestFullAccessToEvents()
        case .reminder: _ = try await store.requestFullAccessToReminders()
        @unknown default: break
        }
    }

    func observeEvents(_ onChange: @escaping WorkflowStoreChange) -> () -> Void {
        let center = NotificationCenter.default
        let token = center.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { _ in
            MainActor.assumeIsolated { onChange() }
        }
        return { center.removeObserver(token) }
    }

    func events(_ interval: DateInterval) throws -> [WorkflowEvent] {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { throw StoreError.unavailable }
        let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: nil)
        return store.events(matching: predicate).compactMap { event in
            guard event.status != .canceled,
                  let id = event.eventIdentifier, let start = event.startDate, let end = event.endDate else { return nil }
            return WorkflowEvent(
                identifier: id,
                title: event.title ?? "",
                source: event.calendar.title,
                start: start,
                end: end,
                allDay: event.isAllDay,
                joinURL: WorkflowAgenda.meetingURL(explicit: event.url, location: event.location, notes: event.notes),
                occurrenceDate: event.occurrenceDate
            )
        }
    }

    func reminders() async throws -> [WorkflowReminder] {
        guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else { throw StoreError.unavailable }
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        return try await withCheckedThrowingContinuation { continuation in
            _ = store.fetchReminders(matching: predicate) { items in
                guard let items else {
                    continuation.resume(throwing: StoreError.unavailable)
                    return
                }
                continuation.resume(returning: items.filter { !$0.isCompleted }.map { reminder in
                    WorkflowReminder(
                        id: reminder.calendarItemIdentifier,
                        title: reminder.title ?? "",
                        list: reminder.calendar.title,
                        due: reminder.dueDateComponents.flatMap(WorkflowDue.init)
                    )
                })
            }
        }
    }

    func create(_ title: String) throws {
        guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess,
              let list = store.defaultCalendarForNewReminders(), list.allowsContentModifications else {
            throw StoreError.unavailable
        }
        let reminder = EKReminder(eventStore: store)
        reminder.calendar = list
        reminder.title = title
        try store.save(reminder, commit: true)
    }
}

private enum StoreError: Error {
    case unavailable
}

extension WorkflowModel {
    static func live(defaults: UserDefaults) -> WorkflowModel {
        let store = WorkflowEventKit()
        return WorkflowModel(
            io: WorkflowIO(
                access: systemAccess,
                request: { feature in
                    if let entity = feature.eventKitEntity { try await store.request(entity) }
                    if feature == .alerts { _ = await SystemNotifications.shared.requestPermission() }
                },
                events: { try await store.events($0) },
                reminders: { try await store.reminders() },
                create: { try await store.create($0) },
                alert: postMeetingNotice,
                open: { NSWorkspace.shared.open($0) },
                shortcut: runShortcut,
                calendarAccess: { systemEventKitAccess(.calendar) },
                observeEvents: { await store.observeEvents($0) }
            ),
            defaults: defaults,
            activity: .live(),
            calendarSleep: { try await Task.sleep(for: .seconds($0)) }
        )
    }

    private static func systemAccess(_ feature: WorkflowFeature) async -> WorkflowAccess {
        guard feature == .alerts else { return systemEventKitAccess(feature) }
        switch await SystemNotifications.shared.authorization() {
        case .authorized, .provisional, .ephemeral: return .granted
        case .notDetermined: return .needsAccess
        case .denied: return .denied
        @unknown default: return .unavailable
        }
    }

    private static func systemEventKitAccess(_ feature: WorkflowFeature) -> WorkflowAccess {
        guard let entity = feature.eventKitEntity, let key = feature.usageDescriptionKey,
              Bundle.main.object(forInfoDictionaryKey: key) != nil else { return .unavailable }
        switch EKEventStore.authorizationStatus(for: entity) {
        case .fullAccess: return .granted
        case .notDetermined: return .needsAccess
        case .writeOnly: return .limited
        case .denied, .restricted: return .denied
        @unknown default: return .unavailable
        }
    }

    private static func postMeetingNotice() {
        SystemNotifications.shared.post(Notice(
            id: "meeting-\(UUID().uuidString)",
            title: tr("Meeting soon", "Reunião em breve", "Reunión próxima"),
            body: tr(
                "A meeting starts within five minutes.",
                "Uma reunião começa em até cinco minutos.",
                "Una reunión empieza en cinco minutos o menos."
            )
        ))
    }

    private static func runShortcut(_ name: String) async -> Bool {
        await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            process.arguments = ["run", name]
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus == 0) }
            do {
                try process.run()
            } catch {
                continuation.resume(returning: false)
            }
        }
    }
}

private extension WorkflowFeature {
    var eventKitEntity: EKEntityType? {
        switch self {
        case .calendar: .event
        case .reminders: .reminder
        case .alerts: nil
        }
    }

    var usageDescriptionKey: String? {
        switch self {
        case .calendar: "NSCalendarsFullAccessUsageDescription"
        case .reminders: "NSRemindersFullAccessUsageDescription"
        case .alerts: nil
        }
    }
}
