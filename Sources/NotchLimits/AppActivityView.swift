import SwiftUI

@MainActor
struct AppActivitySection: View {
    @ObservedObject var activity: AppActivity

    var body: some View {
        if activity.phase != .off {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Tag(tr("App activity · This session", "Atividade de apps · Nesta sessão", "Actividad de apps · Esta sesión"))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    AppActivityControls(activity: activity)
                }
                if let appID = activity.goalApp { goal(appID) }
                if activity.totals.isEmpty {
                    Text(tr("No app activity yet.", "Nenhuma atividade de apps ainda.", "Todavía no hay actividad de apps."))
                        .secondaryText()
                }
                ForEach(otherApps, id: \.key) { appID, seconds in
                    HStack(spacing: 8) {
                        AppActivityID(value: appID)
                        Spacer(minLength: 0)
                        Text(activityTime(seconds)).font(Theme.body.monospacedDigit())
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private var otherApps: [(key: String, value: TimeInterval)] {
        let count = activity.goalApp == nil ? 3 : 2
        return Array(activity.totals.filter { $0.key != activity.goalApp }.sorted(by: byDuration).prefix(count))
    }

    private func byDuration(_ left: (key: String, value: TimeInterval), _ right: (key: String, value: TimeInterval)) -> Bool {
        left.value == right.value ? left.key < right.key : left.value > right.value
    }

    private func goal(_ appID: String) -> some View {
        let current = activityTime(activity.goalSeconds)
        let target = activityTime(TimeInterval(activity.goalMinutes * 60))
        let met = activity.goalSeconds >= TimeInterval(activity.goalMinutes * 60)
        return VStack(alignment: .leading, spacing: 3) {
            Tag(met ? tr("Goal reached", "Meta atingida", "Meta alcanzada") : tr("Focus goal", "Meta de foco", "Meta de concentración"))
            HStack(spacing: 8) {
                AppActivityID(value: appID)
                Spacer(minLength: 0)
                Text(tr("\(current) of \(target)", "\(current) de \(target)", "\(current) de \(target)"))
                    .font(Theme.body.monospacedDigit())
            }
        }
        .accessibilityElement(children: .combine)
    }
}

@MainActor
struct AppActivitySettings: View {
    @ObservedObject var activity: AppActivity

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Tag(tr("App activity", "Atividade de apps", "Actividad de apps"))
            if activity.phase == .off {
                Text(tr(
                    "Measure active time in foreground apps for this session. Totals stay in memory until you quit.",
                    "Meça o tempo ativo em apps em primeiro plano nesta sessão. Os totais ficam na memória até você sair.",
                    "Mide el tiempo activo en apps en primer plano durante esta sesión. Los totales quedan en memoria hasta salir."
                ))
                .secondaryText().fixedSize(horizontal: false, vertical: true)
                Chip(tr("Start tracking this session", "Medir nesta sessão", "Medir en esta sesión"), on: false) { activity.start() }
            } else {
                HStack(spacing: 6) {
                    AppActivityControls(activity: activity)
                    Chip(tr("Turn off and clear", "Desativar e limpar", "Desactivar y borrar"), on: false) { activity.end() }
                }
                Text(tr(
                    "Counting stops after one minute without input. Clear removes app totals and the selected goal app.",
                    "A contagem para após um minuto sem interação. Limpar apaga os totais e o app escolhido para a meta.",
                    "El recuento se detiene tras un minuto sin interacción. Borrar elimina los totales y la app elegida para la meta."
                ))
                .secondaryText().fixedSize(horizontal: false, vertical: true)
                goalSettings
            }
        }
    }

    private var goalSettings: some View {
        VStack(alignment: .leading, spacing: 6) {
            Tag(tr("Focus goal", "Meta de foco", "Meta de concentración"))
            if activity.totals.isEmpty {
                Text(tr(
                    "Use an app to make it available for the goal.",
                    "Use um app para poder escolhê-lo para a meta.",
                    "Usa una app para poder elegirla para la meta."
                ))
                .secondaryText().fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(spacing: 6) {
                    goalAppMenu
                    if let appID = activity.goalApp { AppActivityID(value: appID) }
                }
                HStack(spacing: 6) {
                    ForEach(AppActivity.goalDurations, id: \.self) { minutes in
                        let value = minutes.formatted(.number.locale(uiLocale))
                        Chip(tr("\(value) min", "\(value) min", "\(value) min"), on: activity.goalMinutes == minutes) {
                            activity.setGoalMinutes(minutes)
                        }
                    }
                }
            }
        }
    }

    private var goalAppMenu: some View {
        let label = tr("Choose goal app", "Escolher app da meta", "Elegir app de la meta")
        return Menu {
            if activity.goalApp != nil {
                Button(tr("Remove goal", "Remover meta", "Quitar meta")) { activity.setGoalApp(nil) }
            }
            ForEach(activity.totals.keys.sorted(), id: \.self) { appID in
                Button(appID) { activity.setGoalApp(appID) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(label).font(Theme.control)
                Image(systemName: "chevron.down").font(Theme.icon).accessibilityHidden(true)
            }
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(Theme.fill, in: Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

@MainActor
private struct AppActivityControls: View {
    @ObservedObject var activity: AppActivity

    var body: some View {
        if activity.phase == .tracking {
            Chip(tr("Pause", "Pausar", "Pausar"), on: false) { activity.pause() }
        } else {
            Chip(tr("Resume", "Retomar", "Reanudar"), on: false) { activity.start() }
        }
        Chip(tr("Clear", "Limpar", "Borrar"), on: false) { activity.clear() }
            .disabled(activity.totals.isEmpty)
    }
}

private struct AppActivityID: View {
    let value: String

    var body: some View {
        Text(value)
            .font(Theme.body)
            .lineLimit(1)
            .truncationMode(.middle)
            .help(value)
    }
}

private func activityTime(_ seconds: TimeInterval) -> String {
    let duration = Duration.seconds(Int(seconds))
    return duration.formatted(.time(pattern: seconds >= 3_600 ? .hourMinuteSecond : .minuteSecond).locale(uiLocale))
}
