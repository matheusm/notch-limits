import SwiftUI

private struct EmojiChoice: Identifiable {
    let id: String
    let title: String

    init(_ id: String, _ title: String) {
        self.id = id
        self.title = title
    }

    static let choices = [
        Self("😀", tr("Smile", "Sorriso", "Sonrisa")),
        Self("😂", tr("Laugh", "Riso", "Risa")),
        Self("❤️", tr("Red heart", "Coração vermelho", "Corazón rojo")),
        Self("👍", tr("Thumbs up", "Positivo", "Pulgar arriba")),
        Self("👏", tr("Clap", "Palmas", "Aplausos")),
        Self("🎉", tr("Party", "Festa", "Fiesta")),
        Self("🔥", tr("Fire", "Fogo", "Fuego")),
        Self("🚀", tr("Rocket", "Foguete", "Cohete")),
        Self("✨", tr("Sparkles", "Brilhos", "Destellos")),
        Self("✅", tr("Check", "Confirmação", "Confirmación")),
        Self("⚠️", tr("Warning", "Aviso", "Aviso")),
        Self("👀", tr("Eyes", "Olhos", "Ojos")),
        Self("🤔", tr("Thinking", "Pensando", "Pensando")),
        Self("👋", tr("Wave", "Aceno", "Saludo")),
        Self("🙏", tr("Thanks", "Obrigado", "Gracias")),
        Self("💡", tr("Idea", "Ideia", "Idea")),
    ]
}

struct WorkstationEmoji: View {
    let copy: (String) -> Void
    @State private var query = ""
    @State private var chosen = ""
    @FocusState private var choosing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WorkstationButton(tr("Open Character Viewer", "Abrir Visualizador de Caracteres", "Abrir Visor de Caracteres"),
                              symbol: "face.smiling") {
                choosing = true
                Task { @MainActor in
                    await Task.yield()
                    NSApp.orderFrontCharacterPalette(nil)
                }
            }
            HStack {
                TextField(tr("Character Viewer selection", "Seleção do Visualizador de Caracteres", "Selección del Visor de Caracteres"),
                          text: $chosen)
                    .textFieldStyle(.plain).font(Theme.body).padding(7)
                    .background(Theme.fill, in: RoundedRectangle(cornerRadius: 6))
                    .focused($choosing)
                IconButton("doc.on.clipboard", label: tr("Copy selection", "Copiar seleção", "Copiar selección")) { copy(chosen) }
                    .disabled(chosen.isEmpty)
            }
            Separator()
            TextField(tr("Search common emoji", "Buscar emojis comuns", "Buscar emojis comunes"), text: $query)
                .textFieldStyle(.plain).font(Theme.body).padding(7)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: 6))
            let choices = EmojiChoice.choices.filter { WorkstationSearch.matches("\($0.id) \($0.title)", query: query) }
            ForEach(choices) { choice in
                WorkstationButton("\(choice.id)  \(choice.title)", symbol: "doc.on.clipboard") { copy(choice.id) }
            }
            if choices.isEmpty {
                Text(tr("No matches", "Nenhum resultado", "Sin resultados")).secondaryText()
            }
        }
    }
}
