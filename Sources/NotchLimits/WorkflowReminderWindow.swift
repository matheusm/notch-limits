import SwiftUI

@MainActor
final class WorkflowReminderWindow {
    static let shared = WorkflowReminderWindow()
    private var window: NSWindow?

    func show(model: WorkflowModel, beforeOpening: () -> Void) {
        guard model.canWriteReminders else { return }
        beforeOpening()
        let window = window.flatMap { $0.isVisible ? $0 : nil } ?? Self.makeWindow(model: model) { [weak self] in
            self?.window?.close()
        }
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    static func makeWindow(model: WorkflowModel, close: @escaping () -> Void = {}) -> NSWindow {
        let window = SettingsWindow.makeWindow(
            WorkflowReminderEditor(model: model, close: close),
            title: tr("Add reminder", "Adicionar lembrete", "Añadir recordatorio")
        )
        window.center()
        return window
    }
}

@MainActor
private struct WorkflowReminderEditor: View {
    @ObservedObject var model: WorkflowModel
    let close: () -> Void
    @State private var draft = ""
    @State private var failed = false
    @FocusState private var editing: Bool

    private var canSubmit: Bool {
        model.canWriteReminders && !model.creating && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("Add reminder", "Adicionar lembrete", "Añadir recordatorio"))
                .font(Theme.title)
                .accessibilityAddTraits(.isHeader)
            Text(tr(
                "Saves to the default Reminders list.",
                "Salva na lista padrão do Lembretes.",
                "Se guarda en la lista predeterminada de Recordatorios."
            ))
                .secondaryText()
            TextField(tr("Reminder title", "Título do lembrete", "Título del recordatorio"), text: $draft)
                .textFieldStyle(.plain)
                .font(Theme.body)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Theme.fill, in: Capsule())
                .focused($editing)
                .onSubmit(submit)
                .disabled(model.creating || !model.canWriteReminders)
            if failed {
                WarningLine(tr("Couldn't save the reminder.", "Não foi possível salvar o lembrete.", "No se pudo guardar el recordatorio."))
            }
            HStack(spacing: 6) {
                Spacer()
                Chip(tr("Cancel", "Cancelar", "Cancelar"), on: false, action: close)
                    .disabled(model.creating)
                Chip(tr("Add", "Adicionar", "Añadir"), on: true, action: submit)
                    .disabled(!canSubmit)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
        .frame(width: Theme.panelWidth)
        .background(Theme.ground)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .onAppear { editing = true }
    }

    private func submit() {
        guard canSubmit else { return }
        Task {
            if await model.createReminder(draft) {
                close()
            } else {
                failed = true
            }
        }
    }
}
