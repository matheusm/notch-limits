import SwiftUI

struct FocusUtilitySettings: View {
    @ObservedObject var utility: FocusUtility
    @State private var minutes: String
    @State private var seconds: String

    init(utility: FocusUtility) {
        self.utility = utility
        _minutes = State(initialValue: String(utility.countdownSeconds / 60))
        _seconds = State(initialValue: String(utility.countdownSeconds % 60))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Tag(tr("Focus tools", "Ferramentas de foco", "Herramientas de enfoque"))
                .accessibilityAddTraits(.isHeader)
            SettingsSwitch(
                title: tr("Show focus tools", "Mostrar ferramentas de foco", "Mostrar herramientas de enfoque"),
                isOn: utility.enabled
            ) {
                utility.setEnabled(!utility.enabled)
            }
            if utility.enabled {
                compactSettings
                countdownSettings
                notebookSettings
                breakSettings
                Text(tr(
                    "Keep Awake prevents idle system sleep. The display can still sleep.",
                    "Manter ativo evita o repouso por inatividade. A tela ainda pode repousar.",
                    "Mantener activo evita el reposo por inactividad. La pantalla puede entrar en reposo."
                )).secondaryText()
            }
        }
    }

    private var compactSettings: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(tr("Preferred compact activity", "Atividade compacta preferida", "Actividad compacta preferida")).font(Theme.body)
            HStack(spacing: 6) {
                ForEach(FocusActivity.allCases, id: \.self) { activity in
                    Chip(activity.title, on: utility.preferred == activity) { utility.setPreferred(activity) }
                }
            }
            Text(tr(
                "When idle, the slot shows another active timer, then the clock if enabled.",
                "Sem atividade, o espaço mostra outro timer ativo e depois o relógio, se ligado.",
                "Si está inactiva, se muestra otro temporizador activo y luego el reloj, si está habilitado."
            )).secondaryText()
        }
    }

    private var countdownSettings: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(tr("Countdown duration", "Duração da contagem", "Duración de la cuenta atrás")).font(Theme.body)
            HStack(spacing: 6) {
                durationField(tr("Minutes", "Minutos", "Minutos"), text: $minutes)
                durationField(tr("Seconds", "Segundos", "Segundos"), text: $seconds)
                IconButton("checkmark", label: tr("Save duration", "Salvar duração", "Guardar duración"), action: saveDuration)
                    .disabled(draftDuration == nil || draftDuration == utility.countdownSeconds)
            }
            if draftDuration == nil {
                Text(tr("Enter a duration of 1 second to 2 hours.",
                        "Digite uma duração de 1 segundo a 2 horas.",
                        "Introduce una duración de 1 segundo a 2 horas.")).secondaryText()
            }
        }
    }

    private var draftDuration: Int? {
        guard let min = Int(minutes), (0...120).contains(min),
              let sec = Int(seconds), (0...59).contains(sec) else { return nil }
        let total = min * 60 + sec
        return (1...7_200).contains(total) ? total : nil
    }

    private func durationField(_ label: String, text: Binding<String>) -> some View {
        HStack(spacing: 4) {
            TextField(label, text: text)
                .textFieldStyle(.plain)
                .font(Theme.body.monospacedDigit())
                .frame(width: 34)
                .padding(4)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: 6))
                .onSubmit(saveDuration)
            Text(label).secondaryText()
        }
    }

    private func saveDuration() {
        if let draftDuration { utility.setCountdownSeconds(draftDuration) }
    }

    private var notebookSettings: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Chip(tr("Quick notes", "Notas rápidas", "Notas rápidas"), on: utility.notesEnabled) {
                    utility.setNotesEnabled(!utility.notesEnabled)
                }
                Chip(tr("Checklist", "Checklist", "Lista de tareas"), on: utility.checklistEnabled) {
                    utility.setChecklistEnabled(!utility.checklistEnabled)
                }
            }
            Text(tr(
                "Notes and tasks are saved as plain text on this Mac.",
                "Notas e tarefas são salvas em texto simples neste Mac.",
                "Las notas y tareas se guardan como texto sin cifrar en este Mac."
            )).secondaryText()
            Chip(
                tr("Notebook typing sounds", "Sons de digitação no caderno", "Sonidos al escribir en el cuaderno"),
                on: utility.typingEnabled
            ) {
                utility.setTypingEnabled(!utility.typingEnabled)
            }
        }
    }

    private var breakSettings: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(tr("Break reminders", "Lembretes de pausa", "Recordatorios de descanso")).font(Theme.body)
            HStack(spacing: 6) {
                Chip(tr("Off", "Desligado", "Desactivados"), on: utility.breakMinutes == nil) { utility.setBreakMinutes(nil) }
                ForEach([20, 45, 60], id: \.self) { minutes in
                    let label = Duration.seconds(minutes * 60).formatted(.units(allowed: [.minutes], width: .abbreviated).locale(uiLocale))
                    Chip(label, on: utility.breakMinutes == minutes) { utility.setBreakMinutes(minutes) }
                }
            }
            if utility.breakMinutes != nil {
                let bannerLabel = utility.breakBanners
                    ? tr("Break banners enabled", "Banners de pausa ativados", "Banners de descanso activados")
                    : tr("Allow break banners", "Permitir banners de pausa", "Permitir banners de descanso")
                Chip(bannerLabel, on: utility.breakBanners) {
                    Task { await utility.setBreakBanners(!utility.breakBanners) }
                }
                .disabled(utility.bannerRequest != nil)
                if utility.bannerDenied {
                    Text(tr(
                        "Banners are unavailable. Reminders still appear in the panel.",
                        "Banners indisponíveis. Os lembretes aparecem no painel.",
                        "Los banners no están disponibles. Los recordatorios aparecen en el panel."
                    )).secondaryText()
                }
            }
        }
    }
}
