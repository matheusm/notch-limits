import SwiftUI

struct ClipboardHistorySettings: View {
    @ObservedObject var history: ClipboardHistory

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Tag(tr("Clipboard history", "Histórico da área de transferência", "Historial del portapapeles"))
                .accessibilityAddTraits(.isHeader)
            SettingsSwitch(
                title: tr("Keep clipboard history", "Guardar histórico de cópias", "Guardar historial de copias"),
                isOn: history.isOn
            ) {
                history.setOn(!history.isOn)
            }
            Text(tr(
                "Keeps up to \(ClipboardHistory.maxEntries) text copies in memory on this Mac. Turning it off or quitting clears them.",
                "Guarda até \(ClipboardHistory.maxEntries) textos na memória deste Mac. Desativar ou sair limpa o histórico.",
                "Guarda hasta \(ClipboardHistory.maxEntries) textos en la memoria de este Mac. Se borra al desactivar la opción o salir."
            ))
            .secondaryText()
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct ClipboardHistoryView: View {
    @ObservedObject var history: ClipboardHistory
    @State private var feedback: (entryID: UUID, message: String)?

    var body: some View {
        if history.isOn {
            VStack(alignment: .leading, spacing: 4) {
                Separator()
                header.padding(.top, 8)
                if history.entries.isEmpty {
                    Text(tr(
                        "New text copies will appear here.",
                        "Novos textos copiados aparecem aqui.",
                        "Los textos copiados aparecen aquí."
                    ))
                    .secondaryText()
                    .padding(.bottom, 4)
                } else {
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(history.entries) { entry in
                                row(entry)
                                if entry.id != history.entries.last?.id { Separator() }
                            }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(maxHeight: 180)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.top, 12)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Tag(tr("Clipboard history", "Histórico da área de transferência", "Historial del portapapeles"))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if let feedback, history.entries.contains(where: { $0.id == feedback.entryID }) {
                Text(feedback.message).secondaryText()
            }
            IconButton("trash", label: tr("Clear clipboard history", "Limpar histórico de cópias", "Borrar historial de copias")) {
                feedback = nil
                history.clear()
                AccessibilityNotification.Announcement(tr("Clipboard history cleared", "Histórico limpo", "Historial borrado")).post()
            }
            .disabled(history.entries.isEmpty)
        }
    }

    private func row(_ entry: ClipboardHistoryEntry) -> some View {
        let preview = entry.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let label = String(preview.prefix(100)) + (preview.count > 100 ? "…" : "")
        return HStack(spacing: 10) {
            Text(label)
                .font(Theme.title)
                .lineLimit(1)
                .accessibilityHidden(true)
            Spacer(minLength: 4)
            IconButton("document.on.document", label: tr("Copy text", "Copiar texto", "Copiar texto")) {
                let message = history.copy(entry.id)
                    ? tr("Copied", "Copiado", "Copiado")
                    : tr("Copy failed", "Falha ao copiar", "No se pudo copiar")
                feedback = (entry.id, message)
                AccessibilityNotification.Announcement(message).post()
            }
            .accessibilityLabel(tr("Copy \(label)", "Copiar \(label)", "Copiar \(label)"))
        }
        .padding(.vertical, 12)
    }
}
