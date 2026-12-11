import SwiftUI

@MainActor
struct FocusTimerSection: View {
    @ObservedObject var timer: FocusTimer

    var body: some View {
        row(timer.state)
    }

    private func row(_ state: FocusTimer.State) -> some View {
        let (title, actionTitle, action) = labels(for: state)
        return HStack(spacing: 8) {
            Image(systemName: "timer")
                .accessibilityHidden(true)
                .iconFace()
                .foregroundStyle(Theme.iconInk)
            Text(title).font(Theme.title)
            FocusTimerReading(timer: timer).font(Theme.figure)
            Spacer(minLength: 0)
            Button(action: action) {
                Text(actionTitle)
                    .font(Theme.control)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Theme.fillOn, in: Capsule())
            }
            .buttonStyle(.plain)
            IconButton("arrow.counterclockwise", label: tr("Reset focus timer", "Reiniciar timer de foco", "Reiniciar temporizador")) {
                timer.reset()
            }
            .disabled(state == .ready)
        }
    }

    private func labels(for state: FocusTimer.State) -> (String, String, () -> Void) {
        let startFocus = tr("Start focus", "Iniciar foco", "Iniciar enfoque")
        switch state {
        case .ready:
            return (tr("Focus timer", "Timer de foco", "Temporizador"), startFocus, timer.start)
        case .running(let interval, _):
            return (interval.label, tr("Pause", "Pausar", "Pausar"), timer.pause)
        case .paused(let interval, _):
            return (interval.pausedLabel, tr("Resume", "Retomar", "Reanudar"), timer.resume)
        case .completed(.focus):
            return (
                tr("Focus complete", "Foco concluído", "Enfoque completado"),
                tr("Start break", "Iniciar intervalo", "Iniciar descanso"),
                timer.start
            )
        case .completed(.rest):
            return (tr("Break complete", "Intervalo concluído", "Descanso completado"), startFocus, timer.start)
        }
    }
}

private struct FocusTimerReading: View {
    @ObservedObject var timer: FocusTimer

    var body: some View {
        TimelineView(.animation(minimumInterval: 1, paused: !timer.isCountingDown)) { _ in
            if let seconds = timer.remainingSeconds { FocusCountdown(seconds: seconds) }
        }
    }
}

struct CompactQuotaBadge: View {
    let peak: Double?

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "gauge.with.dots.needle.50percent")
                .font(Theme.icon)
                .accessibilityHidden(true)
            Text(peak.map { "\(Int($0.rounded()))%" } ?? "–")
                .font(Theme.body.weight(.semibold).monospacedDigit())
        }
        .foregroundStyle(peak.flatMap(alertColor(for:)) ?? Theme.ring)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(tr("Highest quota usage", "Maior uso de cota", "Mayor uso de cuota"))
        .accessibilityValue(peak.map { "\(Int($0.rounded()))%" } ?? tr("No reading", "Sem leitura", "Sin lectura"))
    }
}

private struct FocusCountdown: View {
    let seconds: Int

    var body: some View {
        let duration = Duration.seconds(seconds)
        Text(duration.formatted(.time(pattern: .minuteSecond).locale(uiLocale)))
            .accessibilityLabel(tr("Time remaining", "Tempo restante", "Tiempo restante"))
            .accessibilityValue(duration.formatted(.units(allowed: [.minutes, .seconds], width: .wide).locale(uiLocale)))
    }
}

@MainActor
struct FocusTimerSettings: View {
    @ObservedObject var timer: FocusTimer

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Tag(tr("Focus timer", "Timer de foco", "Temporizador"))
                .accessibilityAddTraits(.isHeader)
            SettingsSwitch(title: tr("Show focus timer", "Mostrar timer de foco", "Mostrar temporizador"), isOn: timer.isOn) {
                timer.setOn(!timer.isOn)
            }
            if timer.isOn {
                ForEach(FocusTimer.Interval.allCases, id: \.self) { interval in
                    durationRow(interval)
                }
            }
        }
    }

    private func durationRow(_ interval: FocusTimer.Interval) -> some View {
        HStack(spacing: 6) {
            Text(interval.label).font(Theme.body)
            Spacer()
            ForEach(interval.choices, id: \.self) { minutes in
                let duration = Duration.seconds(minutes * 60)
                let label = duration.formatted(.units(allowed: [.minutes], width: .wide).locale(uiLocale))
                let selected = timer.minutes(for: interval) == minutes
                Chip(duration.formatted(.units(allowed: [.minutes], width: .abbreviated).locale(uiLocale)), on: selected) {
                    timer.setMinutes(minutes, for: interval)
                }
                .accessibilityLabel("\(interval.label), \(label)")
            }
        }
    }
}

extension FocusTimer.Interval {
    var pausedLabel: String {
        switch self {
        case .focus: tr("Focus paused", "Foco pausado", "Enfoque en pausa")
        case .rest: tr("Break paused", "Intervalo pausado", "Descanso en pausa")
        }
    }

    var label: String {
        switch self {
        case .focus: tr("Focus", "Foco", "Enfoque")
        case .rest: tr("Break", "Intervalo", "Descanso")
        }
    }
}
