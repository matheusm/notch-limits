import SwiftUI

@MainActor
struct WorkflowSection: View {
    @ObservedObject var model: WorkflowModel
    let beforeOpening: () -> Void
    let permitsMeetingHandoff: () -> Bool

    @ObservedObject private var activity: AppActivity

    init(model: WorkflowModel, permitsMeetingHandoff: @escaping () -> Bool, beforeOpening: @escaping () -> Void) {
        self.model = model
        self.beforeOpening = beforeOpening
        self.permitsMeetingHandoff = permitsMeetingHandoff
        activity = model.activity
    }

    var body: some View {
        if model.visible || activity.phase != .off {
            Separator().padding(.top, 10)
            VStack(alignment: .leading, spacing: 8) {
                Tag(tr("Workflow", "Rotina", "Flujo de trabajo"))
                if model.enabled.contains(.calendar) {
                    WorkflowEvents(model: model, beforeOpening: beforeOpening, permitsMeetingHandoff: permitsMeetingHandoff)
                }
                if model.enabled.contains(.reminders) { WorkflowReminders(model: model, beforeOpening: beforeOpening) }
                AppActivitySection(activity: activity)
                if model.canRunFocus {
                    Chip(tr("Run Focus shortcut", "Executar atalho de Foco", "Ejecutar atajo de Concentración"), on: false) {
                        Task { _ = await model.runFocus(beforeOpening: beforeOpening) }
                    }
                    .disabled(model.runningFocus)
                }
                if let issue = model.issue { WarningLine(issue) }
            }
            .padding(.top, 10)
            .task { await model.refresh() }
        }
    }
}

@MainActor
private struct WorkflowEvents: View {
    @ObservedObject var model: WorkflowModel
    let beforeOpening: () -> Void
    let permitsMeetingHandoff: () -> Bool

    var body: some View {
        if model.access[.calendar] == .granted {
            if let message = model.calendarStatus.message {
                Text(message).secondaryText()
            } else if let next = model.nextEvent {
                Tag(model.hasStarted(next) ? tr("In progress", "Em andamento", "En curso")
                    : tr("Next event", "Próximo evento", "Próximo evento"))
                eventRow(next)
                let upcoming = model.events.lazy.filter { $0.id != next.id }.prefix(3)
                if !upcoming.isEmpty {
                    Tag(tr("More events", "Mais eventos", "Más eventos"))
                    ForEach(Array(upcoming)) { eventRow($0) }
                }
            } else {
                Text(tr(
                    "No events in the next seven calendar days.",
                    "Sem eventos nos próximos sete dias.",
                    "No hay eventos en los próximos siete días."
                ))
                    .secondaryText()
            }
        } else {
            WorkflowPanelAccess(title: WorkflowFeature.calendar.name, status: model.access[.calendar])
        }
    }

    private func eventRow(_ event: WorkflowEvent) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(event.displayTitle)
                    .font(Theme.body)
                    .lineLimit(1)
                Text("\(dateLabel(event)) · \(event.source)")
                    .secondaryText()
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if !event.allDay, let host = event.joinURL?.host {
                let title = model.joiningMeeting ? tr("Joining…", "Entrando…", "Uniéndose…") : tr("Join", "Entrar", "Unirse")
                Chip(title, on: false) {
                    Task { await model.join(event.id, permitsHandoff: permitsMeetingHandoff, beforeOpening: beforeOpening) }
                }
                    .disabled(model.joiningMeeting)
                    .help(host)
                    .accessibilityHint(host)
            }
        }
    }

    private func dateLabel(_ event: WorkflowEvent) -> String {
        let calendar = Calendar.autoupdatingCurrent
        let date = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day().locale(uiLocale)
        if event.allDay {
            let lastDay = max(event.start, event.end.addingTimeInterval(-1))
            let label = tr("All day", "Dia todo", "Todo el día")
            let start = event.start.formatted(date)
            return calendar.isDate(event.start, inSameDayAs: lastDay) ? "\(start) · \(label)"
                : "\(start) – \(lastDay.formatted(date)) · \(label)"
        }
        let time = Date.FormatStyle.dateTime.hour().minute().locale(uiLocale)
        return "\(event.start.formatted(date)) · \(event.start.formatted(time))"
    }
}

@MainActor
private struct WorkflowReminders: View {
    @ObservedObject var model: WorkflowModel
    let beforeOpening: () -> Void

    var body: some View {
        if model.access[.reminders] == .granted {
            HStack {
                Tag(WorkflowFeature.reminders.name)
                Spacer()
                IconButton("plus", label: tr("New reminder", "Novo lembrete", "Nuevo recordatorio")) {
                    WorkflowReminderWindow.shared.show(model: model, beforeOpening: beforeOpening)
                }
            }
            if model.reminders.isEmpty {
                Text(tr("No incomplete reminders.", "Nenhum lembrete pendente.", "No hay recordatorios pendientes.")).secondaryText()
            }
            ForEach(Array(model.reminders.prefix(3))) { reminder in
                VStack(alignment: .leading, spacing: 2) {
                    Text(reminder.title.isEmpty
                         ? tr("Untitled reminder", "Lembrete sem título", "Recordatorio sin título") : reminder.title)
                        .font(Theme.body)
                        .lineLimit(1)
                    Text(details(reminder)).secondaryText().lineLimit(1)
                }
            }
        } else {
            WorkflowPanelAccess(title: WorkflowFeature.reminders.name, status: model.access[.reminders])
        }
    }

    private func details(_ reminder: WorkflowReminder) -> String {
        guard let due = reminder.due, let date = due.date(in: .autoupdatingCurrent) else { return reminder.list }
        let day = Date.FormatStyle.dateTime.year().month(.abbreviated).day().locale(uiLocale)
        let format = due.allDay ? day : day.hour().minute()
        return "\(date.formatted(format)) · \(reminder.list)"
    }
}

private struct WorkflowPanelAccess: View {
    let title: String
    let status: WorkflowAccess?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Tag(title)
            Text(status == nil ? tr("Checking access…", "Verificando acesso…", "Comprobando acceso…")
                 : tr(
                    "Manage access in Notch Limits Settings.",
                    "Gerencie o acesso nos Ajustes do Notch Limits.",
                    "Gestiona el acceso en los Ajustes de Notch Limits."
                 ))
                .secondaryText()
        }
    }
}
