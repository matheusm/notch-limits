import SwiftUI

struct FocusUtilitySection: View {
    @ObservedObject var utility: FocusUtility
    let openNotebook: () -> Void

    var body: some View {
        if utility.enabled {
            Separator()
            VStack(alignment: .leading, spacing: 8) {
                Tag(tr("Focus tools", "Ferramentas de foco", "Herramientas de enfoque"))
                    .accessibilityAddTraits(.isHeader)
                timer(.stopwatch)
                timer(.countdown)
                if utility.notesEnabled || utility.checklistEnabled {
                    Button(action: openNotebook) {
                        Label(tr("Notebook", "Caderno", "Cuaderno"), systemImage: "note.text")
                            .font(Theme.control)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Theme.fillOn, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                HStack(spacing: 6) {
                    Chip(tr("Focus sound", "Som de foco", "Sonido de enfoque"), on: utility.soundPlaying) {
                        utility.setSound(!utility.soundPlaying)
                    }
                    Chip(tr("Keep awake", "Manter ativo", "Mantener activo"), on: utility.keepAwake) {
                        utility.setKeepAwake(!utility.keepAwake)
                    }
                }
                if utility.effectFailed {
                    WarningLine(tr("Could not start the selected tool.", "Não foi possível iniciar a ferramenta.", "No se pudo iniciar."))
                }
            }
            .padding(.vertical, 8)
        }
    }

    private func timer(_ activity: FocusActivity) -> some View {
        HStack(spacing: 6) {
            Text(activity.title).font(Theme.body)
            TimelineView(.animation(minimumInterval: 1, paused: !utility.isRunning(activity))) { _ in
                FocusUtilityTime(activity: activity, seconds: utility.seconds(activity)).font(Theme.figure)
            }
            if activity == .countdown, utility.countdownComplete {
                Text(tr("Complete", "Concluída", "Terminada")).secondaryText()
            }
            Spacer(minLength: 4)
            Button(actionTitle(activity)) { utility.toggle(activity) }
                .buttonStyle(.plain)
                .font(Theme.control)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Theme.fillOn, in: Capsule())
                .accessibilityLabel("\(activity.title), \(actionTitle(activity))")
            IconButton("arrow.counterclockwise", label: resetLabel(activity)) { utility.reset(activity) }
                .disabled(!utility.isActive(activity) && !(activity == .countdown && utility.countdownComplete))
        }
    }

    private func actionTitle(_ activity: FocusActivity) -> String {
        if utility.isRunning(activity) { return tr("Pause", "Pausar", "Pausar") }
        if utility.isActive(activity) { return tr("Resume", "Retomar", "Reanudar") }
        return tr("Start", "Iniciar", "Iniciar")
    }

    private func resetLabel(_ activity: FocusActivity) -> String {
        tr("Reset \(activity.title)", "Reiniciar: \(activity.title)", "Reiniciar: \(activity.title)")
    }
}

private struct FocusUtilityTime: View {
    let activity: FocusActivity
    let seconds: Int

    var body: some View {
        let duration = Duration.seconds(seconds)
        Text(duration.formatted(.time(pattern: seconds >= 3_600 ? .hourMinuteSecond : .minuteSecond).locale(uiLocale)))
            .accessibilityLabel(
                activity == .stopwatch ? tr("Elapsed time", "Tempo decorrido", "Tiempo transcurrido")
                    : tr("Time remaining", "Tempo restante", "Tiempo restante")
            )
            .accessibilityValue(duration.formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide).locale(uiLocale)))
    }
}

struct FocusUtilityBreakNotice: View {
    @ObservedObject var utility: FocusUtility

    var body: some View {
        if utility.breakDue {
            HStack {
                Image(systemName: "cup.and.saucer").foregroundStyle(Theme.iconInk).accessibilityHidden(true)
                Text(tr("Time for a break", "Hora de uma pausa", "Hora de una pausa")).font(Theme.body)
                Spacer()
                IconButton("xmark", label: tr("Dismiss break reminder", "Dispensar lembrete", "Descartar recordatorio")) {
                    utility.dismissBreak()
                }
            }
            .padding(.vertical, 6)
        }
    }
}
