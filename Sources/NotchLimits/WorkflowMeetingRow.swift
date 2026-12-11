import SwiftUI

@MainActor
struct WorkflowMeetingRow: View {
    @ObservedObject var model: WorkflowModel
    let beforeOpening: () -> Void
    let meeting: WorkflowMeetingActivity?
    let focus: ActivityFocus?
    let permitsHandoff: () -> Bool
    let detailVisible: Bool

    init(
        model: WorkflowModel,
        beforeOpening: @escaping () -> Void,
        meeting: WorkflowMeetingActivity?,
        focus: ActivityFocus? = nil,
        detailVisible: Bool = true,
        permitsHandoff: @escaping () -> Bool = { true }
    ) {
        self.model = model
        self.beforeOpening = beforeOpening
        self.meeting = meeting
        self.focus = focus
        self.detailVisible = detailVisible
        self.permitsHandoff = permitsHandoff
    }

    var body: some View {
        if meeting != nil || model.liveMeetingIssue != nil {
            VStack(alignment: .leading, spacing: 6) {
                if let meeting { meetingRow(meeting) }
                if let issue = model.liveMeetingIssue { WarningLine(issue) }
            }
            .onChange(of: detailVisible ? model.liveMeetingIssue : nil, initial: true) { _, issue in
                if issue != nil { model.markLiveMeetingIssuePresented() }
            }
        }
    }

    private func meetingRow(_ meeting: WorkflowMeetingActivity) -> some View {
        let time = meeting.start.formatted(.dateTime.hour().minute().locale(uiLocale))
        let title = meeting.canJoin ? tr("Join", "Entrar", "Unirse") : tr("Joining…", "Entrando…", "Uniéndose…")
        return HStack(spacing: 8) {
            Image(systemName: meeting.phase.symbol)
                .iconFace()
                .foregroundStyle(Theme.iconInk)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(meeting.title)
                    .font(Theme.body)
                    .lineLimit(1)
                Text("\(meeting.phase.title) · \(time)")
                    .secondaryText()
                    .lineLimit(1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(meeting.phase.title), \(meeting.title), \(time)")
            Spacer(minLength: 0)
            Chip(title, on: false) {
                Task { await model.joinLiveMeeting(meeting.id, permitsHandoff: permitsHandoff, beforeOpening: beforeOpening) }
            }
            .disabled(!meeting.canJoin || !detailVisible)
            .activityFocus(focus, .meeting(meeting.id))
            .accessibilityLabel("\(title) · \(meeting.title)")
        }
    }
}

extension WorkflowCalendar.Status {
    var message: String? {
        switch self {
        case .loading: tr("Loading events…", "Carregando eventos…", "Cargando eventos…")
        case .checking: tr("Checking access…", "Verificando acesso…", "Comprobando acceso…")
        case .unavailable: tr("Couldn't read events.", "Não foi possível ler os eventos.", "No se pudieron leer los eventos.")
        case .ready: nil
        }
    }
}
