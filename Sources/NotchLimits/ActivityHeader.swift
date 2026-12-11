import SwiftUI

struct ActivityIndicator: View {
    static var label: String { tr("New notification", "Nova notificação", "Nueva notificación") }

    var body: some View {
        Circle().fill(.white).frame(width: 4, height: 4)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

enum ActivityHeaderUpdates {
    case seconds, minutes, `static`
}

extension LiveActivityProjection {
    func headerUpdates(expanded: Bool) -> ActivityHeaderUpdates {
        guard !expanded else { return .static }
        if mode == .focus, focus?.isPaused == false { return .seconds }
        return mode == .clock ? .minutes : .static
    }
}

extension NotchModel {
    func headerUpdates(for summary: LiveActivityProjection) -> ActivityHeaderUpdates {
        surfaceVisible ? summary.headerUpdates(expanded: expanded) : .static
    }
}

extension FocusTimerActivity {
    var compactTime: String {
        let seconds = seconds()
        return Duration.seconds(seconds)
            .formatted(.time(pattern: seconds >= 3_600 ? .hourMinuteSecond : .minuteSecond).locale(uiLocale))
    }
}

extension Store {
    private var quotaLabels: [String] {
        if accounts.isEmpty { return [tr("No accounts found", "Nenhuma conta encontrada", "No se encontraron cuentas")] }
        return accounts.map { account in
            let percent = usage[account.id]?.peak.map { ($0 / 100).formatted(.percent.precision(.fractionLength(0)).locale(uiLocale)) }
            return "\(account.name): \(percent ?? tr("No reading", "Sem leitura", "Sin lectura"))"
        }
    }

    var menuBarActivityLabel: String {
        (["Notch Limits"] + quotaLabels + (activities.hasIndicator ? [ActivityIndicator.label] : [])).joined(separator: ", ")
    }

    func activityHeaderValue(_ summary: LiveActivityProjection, date: Date) -> String {
        var labels = quotaLabels
        switch summary.mode {
        case .focus:
            if let focus = summary.focus {
                let title = focus.interval.map { focus.isPaused ? $0.pausedLabel : $0.label } ?? focus.activity.title
                labels += [title, focus.compactTime]
                if focus.isPaused, focus.interval == nil { labels.append(tr("Paused", "Em pausa", "En pausa")) }
            }
        case .meeting:
            if let meeting = summary.meeting { labels.append(meeting.phase.title) }
        case .music:
            if let track = summary.track { labels += [track.title, track.artist].compactMap { $0 } }
        case .clock:
            let time = notchClockTime(date)
            labels.append(tr("Local time \(time)", "Horário local \(time)", "Hora local \(time)"))
        case .rings: break
        }
        if summary.hasIndicator { labels.append(ActivityIndicator.label) }
        return labels.joined(separator: ", ")
    }
}
