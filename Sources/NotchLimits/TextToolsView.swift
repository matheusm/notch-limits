import SwiftUI

@MainActor
struct TextToolsView: View {
    @ObservedObject var model: TextToolsSession
    @State private var clipboardStatus: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                title
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 5) {
                        Tag(tr("Source text", "Texto original", "Texto original"))
                        Spacer()
                        let pasteLabel = tr("Append clipboard text", "Anexar texto copiado", "Añadir texto copiado")
                        IconButton("clipboard", label: pasteLabel, action: paste)
                        copyButton(model.source, label: tr("Copy source text", "Copiar texto original", "Copiar texto original"))
                    }
                    editor($model.source, label: tr("Source text", "Texto original", "Texto original"), height: 82)
                }
                TextToolsDictationView(model: model)
                Separator()
                rewriteControls
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Tag(tr("Rewrite result", "Texto reescrito", "Texto reescrito"))
                        Spacer()
                        copyButton(model.result, label: tr("Copy rewrite result", "Copiar texto reescrito", "Copiar texto reescrito"))
                    }
                    editor($model.result, label: tr("Rewrite result", "Texto reescrito", "Texto reescrito"), height: 82)
                        .disabled(model.isRewriting)
                }
                Text(tr(
                    "Closing this window clears the text.",
                    "Fechar esta janela descarta o texto.",
                    "Cerrar esta ventana borra el texto."
                ))
                .secondaryText()
            }
            .padding(20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            model.interruptDictation()
        }
    }

    private var title: some View {
        HStack {
            Text(TextToolsSection.title).font(Theme.title).accessibilityAddTraits(.isHeader)
            Spacer()
            if let clipboardStatus { Text(clipboardStatus).secondaryText() }
            let label = tr("Check availability", "Verificar disponibilidade", "Comprobar disponibilidad")
            IconButton("arrow.clockwise", label: label, action: model.refreshAvailability)
        }
    }

    private var rewriteControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Tag(tr("On-device rewrite", "Reescrita local", "Reescritura local"))
                Spacer()
                if model.isRewriting {
                    Text(tr("Rewriting…", "Reescrevendo…", "Reescribiendo…")).secondaryText()
                    let label = tr("Cancel rewrite", "Cancelar reescrita", "Cancelar reescritura")
                    IconButton("xmark", label: label, action: model.cancelRewrite)
                } else {
                    ForEach(TextRewrite.allCases, id: \.self) { action in
                        WorkstationButton(action.title, symbol: action == .polish ? "pencil" : "arrow.down.right.and.arrow.up.left") {
                            model.rewrite(action)
                        }
                        .fixedSize()
                        .disabled(!model.canRewrite)
                    }
                }
            }
            if let error = model.rewriteError { WarningLine(error) }
            if !model.rewriteReady {
                Text(tr("Requires macOS 26 and Apple Intelligence ready on this Mac.",
                        "Requer macOS 26 e Apple Intelligence pronta neste Mac.",
                        "Requiere macOS 26 y Apple Intelligence lista en este Mac."))
                    .secondaryText()
            } else if model.rewriteInputTooLong {
                WarningLine(tr(
                    "The text is too long. Try a shorter passage.",
                    "O texto é longo demais. Tente um trecho menor.",
                    "El texto es demasiado largo. Prueba con un fragmento más corto."
                ))
            }
        }
    }

    private func editor(_ text: Binding<String>, label: String, height: CGFloat) -> some View {
        TextEditor(text: text)
            .accessibilityLabel(label)
            .font(Theme.body)
            .scrollContentBackground(.hidden)
            .frame(height: height)
            .padding(5)
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: 6))
    }

    private func paste() {
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else {
            clipboardStatus = tr("Clipboard has no text", "Nada de texto na área de transferência", "El portapapeles no contiene texto")
            return
        }
        model.appendToSource(text)
        clipboardStatus = tr("Pasted", "Colado", "Pegado")
    }

    private func copyButton(_ text: String, label: String) -> some View {
        IconButton("doc.on.doc", label: label) {
            clipboardStatus = WorkstationPlatform.copy(text)
                ? tr("Copied", "Copiado", "Copiado")
                : tr("Couldn’t copy", "Não foi possível copiar", "No se pudo copiar")
        }
        .disabled(text.isEmpty)
    }
}

@MainActor
private struct TextToolsDictationView: View {
    @ObservedObject var model: TextToolsSession

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 10) {
                Tag(tr("On-device dictation", "Ditado local", "Dictado local"))
                localeMenu
                Spacer()
                dictationAction
            }
            if let status { Text(status).secondaryText() }
            if !model.transcript.isEmpty { Text(model.transcript).font(Theme.body).lineLimit(2) }
            if let error = model.speechError { WarningLine(error) }
        }
    }

    private var localeMenu: some View {
        Menu {
            ForEach(model.locales, id: \.self) { locale in
                Button(TextToolsSession.localeName(locale)) { model.selectLocale(locale) }
            }
        } label: {
            Text(TextToolsSession.localeName(model.selectedLocale)).font(Theme.control).lineLimit(1)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel(tr("Dictation language", "Idioma do ditado", "Idioma del dictado"))
        .accessibilityValue(TextToolsSession.localeName(model.selectedLocale))
        .disabled(model.dictationPhase != .idle || model.locales.isEmpty)
    }

    @ViewBuilder private var dictationAction: some View {
        switch model.dictationPhase {
        case .requesting, .finishing:
            EmptyView()
        case .recording:
            WorkstationButton(tr("Stop dictation", "Parar ditado", "Detener dictado"), symbol: "stop.fill", action: model.stopDictation)
                .fixedSize()
        case .idle:
            if model.speechAccess == .needsPermission && !model.locales.isEmpty {
                WorkstationButton(tr("Allow dictation", "Permitir ditado", "Permitir dictado"), symbol: "lock") {
                    model.requestPermissions()
                }
                .fixedSize()
            } else {
                WorkstationButton(tr("Start dictation", "Iniciar ditado", "Iniciar dictado"), symbol: "mic", action: model.startDictation)
                    .fixedSize()
                    .disabled(model.speechAccess != .authorized || !model.speechSupported)
            }
        }
    }

    private var status: String? {
        switch model.dictationPhase {
        case .requesting: return tr("Waiting for permission…", "Aguardando permissões…", "Esperando permisos…")
        case .recording: return tr("Listening…", "Ouvindo…", "Escuchando…")
        case .finishing: return tr("Finishing transcript…", "Finalizando a transcrição…", "Terminando la transcripción…")
        case .idle: break
        }
        if model.speechAccess == .unavailable {
            return tr(
                "Dictation requires the Notch Limits app bundle.",
                "O ditado requer o aplicativo Notch Limits empacotado.",
                "El dictado requiere la aplicación Notch Limits empaquetada."
            )
        }
        if model.speechAccess == .denied {
            return tr("Allow microphone and speech recognition in System Settings.",
                      "Permita microfone e reconhecimento de fala nos Ajustes do Sistema.",
                      "Permite el micrófono y el reconocimiento de voz en Ajustes del Sistema.")
        }
        if model.speechAccess == .needsPermission && !model.locales.isEmpty {
            return tr("Dictation needs microphone and speech recognition access.",
                      "O ditado requer acesso ao microfone e ao reconhecimento de fala.",
                      "El dictado necesita acceso al micrófono y al reconocimiento de voz.")
        }
        if !model.speechSupported {
            return tr(
                "On-device dictation is unavailable for this language.",
                "O ditado local está indisponível neste idioma.",
                "El dictado local no está disponible en este idioma."
            )
        }
        return nil
    }
}
