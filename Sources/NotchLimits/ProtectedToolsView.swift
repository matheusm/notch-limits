import SwiftUI

struct PresentationAction: View {
    let title: String
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Theme.control)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Theme.fillOn, in: Capsule())
                .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
    }
}

@MainActor
struct ProtectedToolsSection: View {
    @ObservedObject var tools: ProtectedTools
    let beforeOpeningWindow: () -> Void

    var body: some View {
        if tools.presentationEnabled {
            Separator().padding(.vertical, 10)
            VStack(alignment: .leading, spacing: 8) {
                presentation
            }
        }
    }

    private var presentation: some View {
        VStack(alignment: .leading, spacing: 6) {
            Tag(tr("Presentation", "Apresentação", "Presentación"))
            HStack(spacing: 6) {
                PresentationAction(tr("Camera & mic", "Câmera e microfone", "Cámara y micrófono")) {
                    beforeOpeningWindow()
                    PresentationWindows.shared.show(.camera)
                }
                PresentationAction(tr("Teleprompter", "Teleprompter", "Teleprónter")) {
                    beforeOpeningWindow()
                    PresentationWindows.shared.show(.teleprompter)
                }
            }
            HStack(spacing: 6) {
                if let start = tools.meetingStart {
                    PresentationAction(tr("End meeting", "Encerrar reunião", "Finalizar reunión")) { tools.toggleMeeting() }
                    TimelineView(.periodic(from: start, by: 1)) { context in
                        let elapsed = Duration.seconds(max(0, Int(context.date.timeIntervalSince(start))))
                        Text(elapsed.formatted(.time(pattern: .hourMinuteSecond)))
                            .font(Theme.body.monospacedDigit())
                    }
                    .accessibilityLabel(tr("Meeting elapsed time", "Tempo de reunião", "Tiempo de reunión"))
                } else {
                    PresentationAction(tr("Start meeting timer", "Cronometrar reunião", "Cronometrar reunión")) {
                        tools.toggleMeeting()
                    }
                }
            }
        }
    }
}

@MainActor
struct ProtectedToolsSettings: View {
    @ObservedObject var tools: ProtectedTools

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Tag(tr("In-app alerts and presentation", "Alertas no app e apresentação", "Alertas en la app y presentación"))
            Chip(
                tr("Notification inbox", "Caixa de notificações", "Bandeja de notificaciones"),
                on: tools.inboxEnabled
            ) { tools.setInbox(!tools.inboxEnabled) }
            HStack(spacing: 6) {
                sound(.nearLimit)
                sound(.reset)
            }
            Text(tr(
                "Keeps recent quota, battery, command and in-app download events in memory. Quota sounds are independent of macOS banners.",
                "Guarda eventos de cotas, bateria, comandos e downloads do app na memória. Sons de cota independem dos avisos do macOS.",
                "Guarda en memoria eventos de cuotas, batería, comandos y descargas de la app. Los sonidos son independientes de macOS."
            ))
            .secondaryText()
            .fixedSize(horizontal: false, vertical: true)
            Chip(
                tr("Show presentation tools", "Mostrar ferramentas de apresentação", "Mostrar herramientas de presentación"),
                on: tools.presentationEnabled
            ) { tools.setPresentation(!tools.presentationEnabled) }
        }
    }

    private func sound(_ kind: QuotaNoticeKind) -> some View {
        let on = tools.sounds.contains(kind)
        return Chip(kind.soundLabel, on: on) { tools.setSound(kind, on: !on) }
    }
}
