import Foundation

struct WorkflowMeetingActivity: Equatable, Identifiable {
    enum Phase: Equatable {
        case imminent, inProgress

        var title: String {
            switch self {
            case .imminent: tr("Meeting soon", "Reunião em breve", "Reunión próxima")
            case .inProgress: tr("Meeting in progress", "Reunião em andamento", "Reunión en curso")
            }
        }

        var symbol: String {
            switch self {
            case .imminent: "calendar.badge.clock"
            case .inProgress: "video"
            }
        }
    }

    let id: String
    let phase: Phase
    let start: Date
    let end: Date
    let title: String
    let canJoin: Bool
}
