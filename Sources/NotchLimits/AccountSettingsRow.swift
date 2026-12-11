import SwiftUI

struct AccountSettingsRow: View {
    let account: Account
    @ObservedObject var model: AccountSettings
    let isFirst: Bool
    let isLast: Bool
    @State private var draft = ""
    @FocusState private var editing: Bool

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 12) {
                iconMenu
                VStack(alignment: .leading, spacing: 2) {
                    nameField
                    Text("\(account.provider.title) · \(abbreviate(account.provider.path, home: model.home))")
                        .secondaryText()
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .opacity(account.enabled ? 1 : 0.4)   // escondida fica apagada, como dado velho no painel
            Chip(account.enabled ? tr("Shown", "Visível", "Visible") : tr("Hidden", "Oculta", "Oculta"), on: account.enabled) {
                model.setEnabled(!account.enabled, id: account.id)
            }
            .accessibilityLabel(tr("Show \(account.name)", "Mostrar \(account.name)", "Mostrar \(account.name)"))
            .disabled(model.isLastShown(account.id))
            IconButton("chevron.up", label: tr("Move up", "Mover para cima", "Subir")) { model.move(id: account.id, by: -1) }
                .disabled(isFirst)
            IconButton("chevron.down", label: tr("Move down", "Mover para baixo", "Bajar")) { model.move(id: account.id, by: 1) }
                .disabled(isLast)
        }
    }

    /// Campo sem borda no estilo do nome no painel; a cápsula só aparece durante a edição, sem mover o texto
    private var nameField: some View {
        TextField(tr("Name", "Nome", "Nombre"), text: $draft, prompt: Text(tr("Name", "Nome", "Nombre")))
            .labelsHidden()
            .textFieldStyle(.plain)
            .font(Theme.panelHeading)
            .focused($editing)
            .onSubmit(commitName)
            .onChange(of: editing) { _, focused in if !focused { commitName() } }
            .onChange(of: account.name) { _, name in draft = name }
            .onAppear { draft = account.name }
            .onDisappear { [draft] in
                // Ao trocar de seção durante a edição, o campo pode sair antes de receber a perda de foco.
                if editing { Task { model.rename(draft, id: account.id) } }
            }
            .padding(.horizontal, 6).padding(.vertical, 1)
            .background(editing ? Theme.fill : .clear, in: Capsule())
            .padding(.horizontal, -6)
    }

    /// O ícone da conta num botão de ícone; o menu que abre pode ser o do sistema
    private var iconMenu: some View {
        let known = ["claude", "codex"] + extraIcons.map(\.symbol)
        return Menu {
            let icon = Binding(get: { account.glyph.name }, set: { model.setIcon($0, id: account.id) })
            Picker(tr("Icon", "Ícone", "Icono"), selection: icon) {
                Text("Claude").tag("claude")
                Text("Codex").tag("codex")
                ForEach(extraIcons, id: \.symbol) { icon in
                    Label(icon.label, systemImage: icon.symbol).tag(icon.symbol)
                }
                // ícone próprio vindo do arquivo: aparece com o nome cru do símbolo
                if !known.contains(account.glyph.name) {
                    Text(account.glyph.name).tag(account.glyph.name)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            GlyphMark(glyph: account.glyph, tint: .white, size: 24)
                .frame(width: 36, height: 36)
                .panelSurface(radius: 10)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(tr("Icon", "Ícone", "Icono"))
        .help(tr("Icon", "Ícone", "Icono"))
    }

    /// Volta ao nome salvo quando o campo fica vazio
    private func commitName() {
        model.rename(draft, id: account.id)
        draft = model.list.first { $0.id == account.id }?.name ?? draft
    }
}
