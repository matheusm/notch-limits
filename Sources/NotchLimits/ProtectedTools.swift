import AppKit
import Combine

enum QuotaNoticeKind: String {
    case nearLimit, reset

    var soundLabel: String {
        switch self {
        case .nearLimit: tr("Limit warning sound", "Som de aviso de limite", "Sonido de aviso de límite")
        case .reset: tr("Quota reset sound", "Som de renovação da cota", "Sonido de renovación de cuota")
        }
    }

    var preferenceKey: String { "quotaNoticeSound." + rawValue }
}

@MainActor
final class ProtectedTools: ObservableObject {
    static let shared = ProtectedTools(
        defaults: .standard,
        play: { _ in NSSound.beep() },
        onDisablePresentation: { PresentationWindows.shared.close() },
        inboxDidChange: { SystemMaintenanceWindow.shared.refreshChargeChannels() }
    )

    static let capacity = 6
    @Published private(set) var inboxEnabled: Bool
    @Published private(set) var presentationEnabled: Bool
    @Published private(set) var notificationSnapshot: NotificationInboxSnapshot
    @Published private(set) var meetingStart: Date?
    @Published private(set) var sounds: Set<QuotaNoticeKind>

    private let defaults: UserDefaults?
    private let play: (QuotaNoticeKind) -> Void
    private let onDisablePresentation: () -> Void
    private let now: () -> ContinuousClock.Instant
    private let schedule: InboxSchedule
    private var records: [String: Record] = [:]
    private var seen: [String: ContinuousClock.Instant] = [:]
    private var deadline: ContinuousClock.Instant?
    private var deadlineGeneration = UUID()
    private var cancelDeadline: (() -> Void)?
    private var presented = false
    private var enabledSince: ContinuousClock.Instant?
    private var sessionActive = true
    private var stopped = false
    private var actionError: String?
    private let inboxDidChange: () -> Void

    private struct Record {
        var event: InboxEvent
        var accountID: String?
        var legacy: Notice?
        var handler: InboxHandler?
    }

    var notices: [Notice] {
        notificationSnapshot.items.map { item in
            records[item.id]?.legacy ?? Notice(id: item.id, title: item.title, body: item.context)
        }
    }

    init(defaults: UserDefaults? = nil,
         play: @escaping (QuotaNoticeKind) -> Void = { _ in },
         onDisablePresentation: @escaping () -> Void = {},
         inboxDidChange: @escaping () -> Void = {},
         now: @escaping () -> ContinuousClock.Instant = { .now },
         schedule: InboxSchedule? = nil) {
        self.defaults = defaults
        self.play = play
        self.onDisablePresentation = onDisablePresentation
        self.inboxDidChange = inboxDidChange
        self.now = now
        self.schedule = schedule ?? scheduleInboxDeadline
        inboxEnabled = defaults?.bool(forKey: "quotaNoticeInbox") ?? false
        notificationSnapshot = NotificationInboxSnapshot(isEnabled: defaults?.bool(forKey: "quotaNoticeInbox") ?? false)
        presentationEnabled = defaults?.bool(forKey: "presentationTools") ?? false
        sounds = Set([.nearLimit, .reset].filter { defaults?.bool(forKey: $0.preferenceKey) == true })
    }

    func setInbox(_ on: Bool) {
        guard on != inboxEnabled else { return }
        inboxEnabled = on
        defaults?.set(on, forKey: "quotaNoticeInbox")
        if on {
            enabledSince = now()
            reconcileNotices()
        } else {
            presented = false
            clearNotices()
        }
        inboxDidChange()
    }

    func clearNotices() {
        records.removeAll()
        actionError = nil
        reconcileNotices()
    }

    func stopInbox() {
        stopped = true
        presented = false
        seen.removeAll()
        clearNotices()
    }

    func setInboxSessionActive(_ active: Bool) {
        sessionActive = active
        if !active { presented = false }
        reconcileNotices()
    }

    func setInboxPresented(_ visible: Bool, displayedIDs: Set<String>) {
        presented = visible && sessionActive && inboxEnabled
        if presented {
            for id in displayedIDs { records[id]?.event.isRead = true }
        }
        reconcileNotices()
    }

    func invalidateQuotaNotices(except accounts: Set<String>) {
        records = records.filter { _, record in record.accountID.map(accounts.contains) ?? true }
        reconcileNotices()
    }

    func invalidateInboxEvent(_ id: String) {
        records.removeValue(forKey: id)
        reconcileNotices()
    }

    func invalidateInboxEvents(kind: InboxEventKind) {
        records = records.filter { $0.value.event.kind != kind }
        reconcileNotices()
    }

    func receiveEvent(_ event: InboxEvent, accountID: String? = nil, handler: InboxHandler? = nil) {
        admit(Record(event: event, accountID: accountID, handler: handler))
    }

    private func admit(_ record: Record) {
        let event = record.event
        let current = now()
        defer { reconcileNotices() }
        guard !stopped, event.admittedAt <= current, event.expiresAt > current else { return }
        if let priorDeadline = seen[event.id], priorDeadline > current {
            if records[event.id] != nil {
                records[event.id]?.event.title = event.title
                records[event.id]?.event.context = event.context
            }
            return
        }
        seen[event.id] = event.expiresAt
        guard inboxEnabled, enabledSince.map({ event.admittedAt >= $0 }) ?? true else { return }
        if let accountID = record.accountID {
            let superseded: InboxEventKind = event.kind == .quotaWarning ? .quotaReset : .quotaWarning
            records = records.filter { $0.value.accountID != accountID || $0.value.event.kind != superseded }
        }
        records[event.id] = record
        records[event.id]?.event.isRead = presented || event.isRead
    }

    func reconcileNotices() {
        let current = now()
        seen = seen.filter { $0.value > current }
        records = records.filter { $0.value.event.expiresAt > current }
        let events: [InboxEvent] = records.values.map { $0.event }
        let sorted = events.sorted { left, right in
            if left.admittedAt == right.admittedAt { return left.id < right.id }
            return left.admittedAt > right.admittedAt
        }
        for item in sorted.dropFirst(Self.capacity) { records.removeValue(forKey: item.id) }
        let retained = Array(sorted.prefix(Self.capacity))
        let indicatorUntil = retained.lazy.filter { !$0.isRead && $0.indicatorUntil > current }.map(\.indicatorUntil).max()
        let visible = inboxEnabled && sessionActive && !stopped
        let snapshot = NotificationInboxSnapshot(
            isEnabled: inboxEnabled && !stopped,
            items: visible ? retained : [],
            indicatorUntil: visible ? indicatorUntil : nil,
            actionError: visible ? actionError : nil
        )
        if snapshot != notificationSnapshot { notificationSnapshot = snapshot }
        let next = (retained.map(\.expiresAt) + [indicatorUntil].compactMap { $0 }).min()
        guard next != deadline else { return }
        let generation = UUID()
        deadlineGeneration = generation
        deadline = next
        cancelDeadline?()
        cancelDeadline = next.map { fireAt in
            schedule(fireAt) { [weak self] in
                guard let self, deadlineGeneration == generation, deadline == fireAt else { return }
                deadline = nil
                cancelDeadline = nil
                reconcileNotices()
            }
        }
    }

    func performInboxAction(id: String, action: InboxAction, beforeHandoff: @escaping () -> Void) -> InboxActionResult {
        reconcileNotices()
        guard sessionActive, let record = records[id], record.event.action == action,
              record.event.availability == .enabled, let handler = record.handler else { return .unavailable }
        records[id]?.event.availability = .busy
        actionError = nil
        reconcileNotices()
        guard canFinishAction(id) else { return .unavailable }
        let result = handler { [weak self] in
            guard let self, canFinishAction(id) else { return false }
            beforeHandoff()
            return canFinishAction(id)
        }
        let outcome = if case .route = result, !canFinishAction(id) { InboxActionResult.unavailable } else { result }
        if records[id]?.event.availability == .busy {
            records[id]?.event.availability = outcome == .unavailable ? .unavailable : .enabled
            if outcome == .unavailable {
                records[id]?.handler = nil
                actionError = tr(
                    "This event’s destination is unavailable.",
                    "O destino deste evento está indisponível.",
                    "El destino de este evento no está disponible."
                )
            }
        }
        reconcileNotices()
        return outcome
    }

    private func canFinishAction(_ id: String) -> Bool {
        sessionActive && records[id].map { $0.event.availability == .busy && $0.event.expiresAt > now() } == true
    }

    func setSound(_ kind: QuotaNoticeKind, on: Bool) {
        if on { sounds.insert(kind) } else { sounds.remove(kind) }
        defaults?.set(on, forKey: kind.preferenceKey)
    }

    func receive(_ notice: Notice, kind: QuotaNoticeKind) {
        playSound(kind)
        guard inboxEnabled else { return }
        records = records.filter { $0.value.legacy?.id != notice.id }
        let start = now()
        let event = InboxEvent(
            id: UUID().uuidString,
            kind: kind == .nearLimit ? .quotaWarning : .quotaReset,
            title: notice.title,
            context: notice.body,
            admittedAt: start,
            expiresAt: start + .seconds(600)
        )
        admit(Record(event: event, legacy: notice))
    }

    func playSound(_ kind: QuotaNoticeKind) {
        if sounds.contains(kind) { play(kind) }
    }

    func receiveQuotaEvent(_ occurrence: QuotaInboxOccurrence) {
        playSound(occurrence.kind)
        receiveEvent(occurrence.event, accountID: occurrence.accountID) { _ in
            .route(.quota(accountID: occurrence.accountID))
        }
    }

    func setPresentation(_ on: Bool) {
        presentationEnabled = on
        defaults?.set(on, forKey: "presentationTools")
        if !on {
            meetingStart = nil
            onDisablePresentation()
        }
    }

    func toggleMeeting(at date: Date = Date()) {
        guard presentationEnabled else { return }
        meetingStart = meetingStart == nil ? date : nil
    }
}
