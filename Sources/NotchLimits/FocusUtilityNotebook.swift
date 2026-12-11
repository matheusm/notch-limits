import SwiftUI

struct FocusUtilityNotebook: View {
    @ObservedObject var utility: FocusUtility
    @ObservedObject private var document: FocusUtilityDocument
    @State private var note: String
    @State private var task = ""
    @State private var reachedLimit = false

    init(utility: FocusUtility) {
        self.utility = utility
        document = utility.document
        _note = State(initialValue: utility.document.note)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(tr("Notebook", "Caderno", "Cuaderno")).font(Theme.title)
                    .accessibilityAddTraits(.isHeader)
                if utility.enabled {
                    if utility.notesEnabled { noteEditor }
                    if utility.notesEnabled && utility.checklistEnabled { Separator() }
                    if utility.checklistEnabled { checklist }
                    if reachedLimit {
                        Text(tr("Text limit reached.", "Limite de texto atingido.", "Límite de texto alcanzado.")).secondaryText()
                    }
                    if document.failed {
                        WarningLine(tr(
                            "Could not read or save the local notebook.",
                            "Não foi possível ler ou salvar o caderno local.",
                            "No se pudo leer o guardar el cuaderno local."
                        ))
                    }
                }
                if !utility.enabled || (!utility.notesEnabled && !utility.checklistEnabled) {
                    Text(tr("Enable notes or the checklist in Settings.",
                            "Ative as notas ou a checklist nos Ajustes.",
                            "Activa las notas o la lista de tareas en Ajustes.")).secondaryText()
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: Theme.panelWidth)
        .frame(maxHeight: 460)
        .fixedSize(horizontal: false, vertical: true)
        .background(Theme.ground)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }

    private var noteEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            let label = tr("Quick notes", "Notas rápidas", "Notas rápidas")
            Tag(label).accessibilityAddTraits(.isHeader)
            TextEditor(text: input($note, limit: FocusUtilityDocument.noteLimit))
                .font(Theme.body)
                .scrollContentBackground(.hidden)
                .padding(4)
                .frame(height: 100)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityLabel(label)
            HStack {
                Text(tr("Save changes to keep them on this Mac.",
                        "Salve as alterações para mantê-las neste Mac.",
                        "Guarda los cambios para conservarlos en este Mac.")).secondaryText()
                Spacer()
                Button(tr("Save note", "Salvar nota", "Guardar nota")) { document.saveNote(note) }
                    .buttonStyle(.plain)
                    .font(Theme.control)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Theme.fillOn, in: Capsule())
                    .disabled(note == document.note)
            }
        }
    }

    private var checklist: some View {
        VStack(alignment: .leading, spacing: 6) {
            Tag(tr("Checklist", "Checklist", "Lista de tareas")).accessibilityAddTraits(.isHeader)
            ForEach(document.tasks) { item in
                HStack {
                    Button { document.toggleTask(item.id) } label: {
                        Label(item.title, systemImage: item.done ? "checkmark.circle.fill" : "circle")
                            .font(Theme.body)
                            .foregroundStyle(item.done ? Theme.dim : .white)
                            .strikethrough(item.done)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(item.done ? .isSelected : [])
                    Spacer(minLength: 0)
                    IconButton("trash", label: tr("Remove \(item.title)", "Remover \(item.title)", "Eliminar \(item.title)")) {
                        document.removeTask(item.id)
                    }
                }
            }
            if document.tasks.count < FocusUtilityDocument.taskLimit {
                HStack {
                    TextField(tr("New task", "Nova tarefa", "Nueva tarea"), text: input($task, limit: FocusUtilityDocument.titleLimit))
                        .font(Theme.body)
                        .textFieldStyle(.plain)
                        .padding(6)
                        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 6))
                        .onSubmit(addTask)
                    IconButton("plus", label: tr("Add task", "Adicionar tarefa", "Añadir tarea"), action: addTask)
                        .disabled(task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            } else {
                Text(tr("Checklist is full.", "A checklist está cheia.", "La lista está llena.")).secondaryText()
            }
        }
    }

    private func addTask() {
        if document.addTask(task) {
            task = ""
            reachedLimit = false
        }
    }

    private func input(_ text: Binding<String>, limit: Int) -> Binding<String> {
        Binding(get: { text.wrappedValue }, set: { value in
            reachedLimit = value.utf8.count > limit
            guard !reachedLimit, value != text.wrappedValue else { return }
            text.wrappedValue = value
            utility.playTyping()
        })
    }
}

@MainActor
final class FocusUtilityWindow {
    static let shared = FocusUtilityWindow()

    private var window: NSWindow?

    func show(utility: FocusUtility) {
        QuotaPanel.shared.dismiss()
        utility.document.load()
        let window = window ?? Self.makeWindow(FocusUtilityNotebook(utility: utility))
        if self.window == nil {
            self.window = window
            window.center()
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    static func makeWindow(_ view: FocusUtilityNotebook) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = tr("Notch Limits Notebook", "Caderno do Notch Limits", "Cuaderno de Notch Limits")
        window.styleMask = [.titled, .closable]
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = .black
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        return window
    }
}
