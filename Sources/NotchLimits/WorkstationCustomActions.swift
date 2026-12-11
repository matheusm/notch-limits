import SwiftUI

struct WorkstationCustomActions: View {
    @Binding var data: Data
    @State private var selected: WorkstationAction?
    @State private var kind = WorkstationKind.snippet
    @State private var title = ""
    @State private var value = ""
    @State private var failure: String?

    static var full: String {
        tr("Up to 64 actions can be saved.", "É possível salvar até 64 ações.", "Se pueden guardar hasta 64 acciones.")
    }

    var body: some View {
        let library = WorkstationLibrary(data: data)
        VStack(alignment: .leading, spacing: 8) {
            if let failure { WarningLine(failure) }
            Text(tr("Pin actions with the star in the palette. Favorites appear in the quota panel.",
                    "Fixe ações com a estrela na paleta. Os favoritos aparecem no painel de cotas.",
                    "Ancla acciones con la estrella de la paleta. Los favoritos aparecen en el panel de cuotas."))
                .secondaryText().fixedSize(horizontal: false, vertical: true)
            if selected == nil { editor }
            if !library.actions.isEmpty {
                Separator()
                Tag(tr("Saved actions", "Ações salvas", "Acciones guardadas"))
            }
            ForEach(library.actions) { action in
                savedRow(action, favorite: library.isFavorite(action))
                if selected?.id == action.id { editor.padding(.leading, 8) }
            }
        }
    }

    private func savedRow(_ action: WorkstationAction, favorite: Bool) -> some View {
        HStack(spacing: 6) {
            if action.kind == .app {
                Text(action.title).font(Theme.body).lineLimit(1)
                Spacer()
            } else {
                WorkstationButton(action.title, symbol: "pencil") { edit(action) }
                    .accessibilityHint(tr("Edit action", "Editar ação", "Editar acción"))
            }
            if favorite { Image(systemName: "star.fill").font(Theme.icon).accessibilityHidden(true) }
            IconButton("trash", label: tr("Remove \(action.title)", "Remover \(action.title)", "Eliminar \(action.title)")) {
                var library = WorkstationLibrary(data: data)
                library.remove(action)
                data = library.data
                if selected == action { edit(nil) }
            }
        }
    }

    private var editor: some View {
        let nameLabel = tr("Action name", "Nome da ação", "Nombre de la acción")
        let valueLabel = kind == .snippet ? tr("Text to copy", "Texto para copiar", "Texto para copiar")
            : tr("Exact name in Shortcuts", "Nome exato em Atalhos", "Nombre exacto en Atajos")
        return VStack(alignment: .leading, spacing: 8) {
            Tag(selected == nil ? tr("New action", "Nova ação", "Nueva acción") : tr("Edit action", "Editar ação", "Editar acción"))
            HStack(spacing: 4) {
                ForEach([WorkstationKind.snippet, .shortcut, .home], id: \.self) { option in
                    Chip(option.title, on: option == kind) {
                        if option != kind { value = "" }
                        kind = option
                    }
                }
            }
            TextField(nameLabel, text: $title)
                .textFieldStyle(.plain).font(Theme.body).padding(7)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: 6))
            Text(valueLabel).font(Theme.body)
            if kind == .snippet {
                TextEditor(text: $value)
                    .accessibilityLabel(valueLabel)
                    .font(Theme.body).scrollContentBackground(.hidden).frame(height: 58).padding(3)
                    .background(Theme.fill, in: RoundedRectangle(cornerRadius: 6))
            } else {
                TextField(valueLabel, text: $value)
                    .textFieldStyle(.plain).font(Theme.body).padding(7)
                    .background(Theme.fill, in: RoundedRectangle(cornerRadius: 6))
            }
            if kind == .home {
                Text(tr(
                    "Use an existing shortcut with your Home actions.",
                    "Use um atalho existente com suas ações da Casa.",
                    "Usa un atajo existente con tus acciones de Casa."
                ))
                    .secondaryText().fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 6) {
                WorkstationButton(tr("Save action", "Salvar ação", "Guardar acción"), symbol: "checkmark", action: save)
                if selected != nil {
                    IconButton("xmark", label: tr("Cancel editing", "Cancelar edição", "Cancelar edición")) { edit(nil) }
                }
            }
        }
    }

    private func edit(_ action: WorkstationAction?) {
        selected = action
        kind = action?.kind ?? .snippet
        title = action?.title ?? ""
        value = action?.value ?? ""
        failure = nil
    }

    private func save() {
        guard let action = WorkstationAction.custom(kind: kind, title: title, value: value, id: selected?.id ?? UUID().uuidString) else {
            failure = tr("Enter a name (up to 80 characters) and content (up to 8,000 characters).",
                         "Digite um nome (até 80 caracteres) e conteúdo (até 8.000 caracteres).",
                         "Introduce un nombre (hasta 80 caracteres) y contenido (hasta 8000 caracteres).")
            return
        }
        var library = WorkstationLibrary(data: data)
        guard library.save(action) else {
            failure = Self.full
            return
        }
        data = library.data
        edit(nil)
    }
}
