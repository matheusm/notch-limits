import Foundation

enum InboxEventKind: Equatable {
    case quotaWarning, quotaReset, battery, command, download

    var title: String {
        switch self {
        case .quotaWarning: tr("Quota warning", "Aviso de cota", "Aviso de cuota")
        case .quotaReset: tr("Quota reset", "Renovação de cota", "Restablecimiento de cuota")
        case .battery: tr("Battery", "Bateria", "Batería")
        case .command: tr("Command", "Comando", "Comando")
        case .download: tr("Download", "Download", "Descarga")
        }
    }

    var symbol: String {
        switch self {
        case .quotaWarning: "exclamationmark.circle"
        case .quotaReset: "arrow.clockwise"
        case .battery: "battery.50percent"
        case .command: "terminal"
        case .download: "arrow.down.circle"
        }
    }
}

enum InboxAction: Equatable {
    case viewQuota, viewBattery, viewCommand, revealDownload

    var title: String {
        switch self {
        case .viewQuota: tr("View quota", "Ver cota", "Ver cuota")
        case .viewBattery: tr("View battery", "Ver bateria", "Ver batería")
        case .viewCommand: tr("View result", "Ver resultado", "Ver resultado")
        case .revealDownload: tr("Show in Finder", "Mostrar no Finder", "Mostrar en Finder")
        }
    }

    func accessibilityTitle(for event: InboxEvent) -> String {
        [title, event.title, event.context].joined(separator: ", ")
    }
}

enum InboxActionAvailability: Equatable {
    case enabled, busy, unavailable
}

enum InboxRoute: Equatable {
    case quota(accountID: String)
    case command(ticketID: UUID)
}

enum InboxActionResult: Equatable {
    case route(InboxRoute)
    case handedOff
    case unavailable
}

struct InboxEvent: Identifiable, Equatable {
    let id: String
    let kind: InboxEventKind
    var title: String
    var context: String
    let admittedAt: ContinuousClock.Instant
    let expiresAt: ContinuousClock.Instant
    var isRead = false
    var action: InboxAction?
    var availability: InboxActionAvailability = .enabled

    var accessibilityStatus: String {
        let readStatus = isRead ? tr("Read", "Lida", "Leída") : tr("Unread", "Não lida", "No leída")
        return [kind.title, readStatus, context].joined(separator: ", ")
    }

    var symbol: String { kind.symbol }
    var indicatorUntil: ContinuousClock.Instant { min(admittedAt + .seconds(15), expiresAt) }
}

struct NotificationInboxSnapshot: Equatable {
    var isEnabled = false
    var items: [InboxEvent] = []
    var indicatorUntil: ContinuousClock.Instant?
    var actionError: String?
}

typealias InboxHandoff = @MainActor () -> Bool
typealias InboxHandler = @MainActor (InboxHandoff) -> InboxActionResult
typealias InboxSchedule = @MainActor (ContinuousClock.Instant, @escaping @MainActor () -> Void) -> (() -> Void)

@MainActor
func scheduleInboxDeadline(_ deadline: ContinuousClock.Instant, fire: @escaping @MainActor () -> Void) -> () -> Void {
    let task = Task {
        guard (try? await ContinuousClock().sleep(until: deadline)) != nil, !Task.isCancelled else { return }
        fire()
    }
    return { task.cancel() }
}
