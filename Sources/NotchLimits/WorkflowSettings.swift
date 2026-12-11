import SwiftUI

@MainActor
struct WorkflowSettings: View {
    @ObservedObject var model: WorkflowModel
    @State private var shortcut: String

    init(model: WorkflowModel) {
        self.model = model
        _shortcut = State(initialValue: model.focusShortcut)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Tag(tr("Workflow", "Rotina", "Flujo de trabajo"))
            capability(.calendar, description: tr(
                "Read events synced to this Mac, including Google and Outlook through Exchange.",
                "Leia eventos sincronizados neste Mac, incluindo Google e Outlook via Exchange.",
                "Lee eventos sincronizados en este Mac, incluidos Google y Outlook a través de Exchange."
            ))
            if model.enabled.contains(.calendar) {
                capability(.alerts, description: tr(
                    "Notify up to five minutes before eligible meetings while Notch Limits is running.",
                    "Avise até cinco minutos antes de reuniões compatíveis com o Notch Limits aberto.",
                    "Avisa hasta cinco minutos antes de reuniones compatibles mientras Notch Limits está abierto."
                ))
            }
            capability(.reminders, description: tr(
                "Read incomplete reminders. Adding one saves it to your default list.",
                "Leia lembretes pendentes. Ao adicionar um, ele será salvo na lista padrão.",
                "Lee recordatorios pendientes. Al añadir uno, se guarda en tu lista predeterminada."
            ))
            AppActivitySettings(activity: model.activity)
            focusField
        }
        .task { if !model.enabled.isEmpty { await model.refresh() } }
    }

    private func capability(_ feature: WorkflowFeature, description: String) -> some View {
        let on = model.enabled.contains(feature)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Chip(feature.name, on: on) {
                    model.set(feature, !on)
                    Task { await model.refresh(feature) }
                }
                if on, let permission = model.access[feature], permission == .needsAccess || permission == .limited {
                    Chip(tr("Request access", "Pedir acesso", "Solicitar acceso"), on: false) {
                        Task { await model.request(feature) }
                    }
                    .disabled(model.requesting.contains(feature))
                }
            }
            if on {
                Text(description).secondaryText().fixedSize(horizontal: false, vertical: true)
                if let message = accessMessage(feature) { Text(message).secondaryText().fixedSize(horizontal: false, vertical: true) }
                if feature == .calendar, model.access[.calendar] == .granted, model.calendarStatus == .ready, model.events.isEmpty {
                    Text(tr("No upcoming events.", "Nenhum evento próximo.", "No hay eventos próximos.")).secondaryText()
                }
            }
        }
    }

    private func accessMessage(_ feature: WorkflowFeature) -> String? {
        if feature == .calendar, model.access[feature] == nil || model.access[feature] == .granted {
            return model.calendarStatus.message
        }
        switch model.access[feature] {
        case .denied:
            return feature == .alerts
                ? tr(
                    "Check System Settings → Notifications.",
                    "Confira Ajustes do Sistema → Notificações.",
                    "Revisa Ajustes del Sistema → Notificaciones."
                ) : tr(
                    "Check System Settings → Privacy & Security.",
                    "Confira Ajustes do Sistema → Privacidade e Segurança.",
                    "Revisa Ajustes del Sistema → Privacidad y seguridad."
                )
        case .limited:
            return tr(
                "Full Calendar access is required to read events.",
                "A leitura exige acesso total ao Calendário.",
                "Se requiere acceso completo a Calendario para leer eventos."
            )
        case .unavailable:
            return tr(
                "Access is unavailable in this build.",
                "O acesso está indisponível nesta versão.",
                "El acceso no está disponible en esta compilación."
            )
        case .needsAccess where feature == .calendar && !model.failedRequests.contains(feature):
            return tr(
                "macOS requires Full Access for reading events.",
                "O macOS exige acesso total para ler eventos.",
                "macOS requiere acceso completo para leer eventos."
            )
        default:
            return model.failedRequests.contains(feature)
                ? tr("Couldn't request access.", "Não foi possível pedir acesso.", "No se pudo solicitar acceso.")
                : nil
        }
    }

    private var focusField: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                TextField(tr("Focus shortcut name", "Nome do atalho de Foco", "Nombre del atajo de Concentración"), text: $shortcut)
                    .textFieldStyle(.plain)
                    .font(Theme.body)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Theme.fill, in: Capsule())
                IconButton("checkmark", label: tr("Save Focus shortcut", "Salvar atalho de Foco", "Guardar atajo de Concentración")) {
                    model.setFocusShortcut(shortcut)
                    shortcut = model.focusShortcut
                }
                .disabled(shortcut.trimmingCharacters(in: .whitespacesAndNewlines) == model.focusShortcut)
            }
            Text(tr(
                "Use a shortcut you created with Set Focus. Clear the name to remove the panel action.",
                "Use um atalho que você criou com Definir Foco. Apague o nome para remover a ação do painel.",
                "Usa un atajo creado con Definir concentración. Borra el nombre para quitar la acción del panel."
            ))
            .secondaryText()
            .fixedSize(horizontal: false, vertical: true)
            if shortcut.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("-") {
                WarningLine(tr(
                    "The shortcut name must not start with a hyphen.",
                    "O nome do atalho deve começar sem hífen.",
                    "El nombre del atajo debe empezar sin guion."
                ))
            }
        }
    }
}

extension WorkflowFeature {
    var name: String {
        switch self {
        case .calendar: tr("Calendar", "Calendário", "Calendario")
        case .reminders: tr("Apple Reminders", "Lembretes da Apple", "Recordatorios de Apple")
        case .alerts: tr("Meeting reminders", "Avisos de reunião", "Avisos de reunión")
        }
    }
}
