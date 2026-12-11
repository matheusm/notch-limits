import SwiftUI

@MainActor
struct TeleprompterView: View {
    @State private var text: String
    @State private var script: TeleprompterScript?
    @State private var interval = 5

    init(text: String = "", script: TeleprompterScript? = nil) {
        _text = State(initialValue: text)
        _script = State(initialValue: script)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(PresentationWindowKind.teleprompter.title).font(Theme.title).accessibilityAddTraits(.isHeader)
            if let script {
                reading(script)
            } else {
                editing
            }
        }
        .task(id: script?.isPlaying == true ? interval : nil) {
            while script?.isPlaying == true {
                do {
                    try await Task.sleep(for: .seconds(interval))
                } catch {
                    return
                }
                guard !Task.isCancelled else { return }
                script?.tick()
            }
        }
    }

    private var editing: some View {
        VStack(alignment: .leading, spacing: 8) {
            let label = tr("Script (one cue per line)", "Roteiro (um trecho por linha)", "Guion (un fragmento por línea)")
            Text(label).secondaryText()
            TextEditor(text: $text)
                .font(Theme.body)
                .scrollContentBackground(.hidden)
                .padding(6)
                .frame(height: 135)
                .background(Theme.fill, in: .rect(cornerRadius: 6))
                .accessibilityLabel(label)
                .onChange(of: text) { _, value in
                    if value.count > TeleprompterScript.maxCharacters { text = String(value.prefix(TeleprompterScript.maxCharacters)) }
                }
            PresentationAction(tr("Read script", "Ler roteiro", "Leer guion")) {
                script = TeleprompterScript(text)
            }
            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func reading(_ current: TeleprompterScript) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView {
                Text(current.currentCue ?? "")
                    .font(.system(size: 22, weight: .medium))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .id(current.position)
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: 135)
            HStack(spacing: 6) {
                IconButton("chevron.left", label: tr("Previous cue", "Trecho anterior", "Fragmento anterior")) {
                    script?.move(by: -1)
                }
                .disabled(current.position == 0)
                IconButton("chevron.right", label: tr("Next cue", "Próximo trecho", "Siguiente fragmento")) {
                    script?.move(by: 1)
                }
                .disabled(!current.hasNext)
                Text("\(current.position + 1) / \(current.cues.count)").secondaryText().monospacedDigit()
                Spacer()
                PresentationAction(tr("Edit", "Editar", "Editar")) { script = nil }
            }
            HStack(spacing: 6) {
                let play = tr("Auto-advance", "Avanço automático", "Avance automático")
                Chip(play, on: current.isPlaying) { script?.isPlaying.toggle() }
                Spacer()
                IconButton("minus", label: tr("Faster", "Mais rápido", "Más rápido")) { interval -= 1 }.disabled(interval <= 2)
                let speed = tr("\(interval) s / cue", "\(interval) s / trecho", "\(interval) s / fragmento")
                Text(speed).secondaryText().monospacedDigit()
                IconButton("plus", label: tr("Slower", "Mais lento", "Más lento")) { interval += 1 }.disabled(interval >= 20)
            }
        }
    }
}
