import SwiftUI

@MainActor
struct FileActionsCaptureControls: View {
    let action: FileAction
    @ObservedObject var session: FileActionsCaptureSession
    let shelf: FileShelf

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch session.phase {
            case .idle:
                idle
            case .choosing:
                Text(tr("Choose an output folder.", "Escolha a pasta de destino.", "Elige la carpeta de destino.")).secondaryText()
            case .selecting:
                Text(tr("Select a region. Esc cancels.", "Selecione a área. Esc cancela.", "Selecciona una región. Esc cancela."))
                    .secondaryText()
            case .starting:
                Text(tr("Starting recording…", "Iniciando gravação…", "Iniciando grabación…")).secondaryText()
                cancelButton
            case .recording:
                Label(
                    tr("Recording screen · No audio", "Gravando tela · Sem áudio", "Grabando pantalla · Sin audio"),
                    systemImage: "record.circle"
                ).font(Theme.title)
                HStack(spacing: 8) {
                    FileActionButton(tr("Stop & save", "Parar e salvar", "Detener y guardar"), action: session.stopVideo)
                    cancelButton
                }
            case .finishing, .saving:
                Text(tr("Finishing capture…", "Finalizando captura…", "Finalizando captura…")).secondaryText()
            case .scrolling(let count), .adding(let count):
                scrolling(count)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var idle: some View {
        if action == .recordScreen {
            if #available(macOS 15.0, *) {
                let seconds = FileActionsCaptureSession.videoSeconds
                Text(tr(
                    "Records the display with this window, without audio. Stops after \(seconds) seconds.",
                    "Grava a tela onde esta janela está, sem áudio. Para após \(seconds) segundos.",
                    "Graba la pantalla de esta ventana, sin audio. Se detiene tras \(seconds) segundos."
                )).secondaryText()
                startButtons(tr("Start recording", "Iniciar gravação", "Iniciar grabación"))
            } else {
                Text(tr("Requires macOS 15 or later.", "Requer macOS 15 ou posterior.", "Requiere macOS 15 o posterior.")).secondaryText()
            }
        } else if action == .scrollCapture {
            Text(tr(
                "Select the scrolling area. Leave fixed headers and footers outside it.",
                "Selecione a área rolável. Deixe cabeçalhos e rodapés fixos de fora.",
                "Selecciona el área desplazable. Deja fuera las cabeceras y pies fijos."
            )).secondaryText()
            startButtons(tr("Select region", "Selecionar área", "Seleccionar región"))
        } else {
            startButtons(action.title)
        }
    }

    private func startButtons(_ title: String) -> some View {
        HStack(spacing: 8) {
            FileActionButton(title) {
                session.start(action, screen: NSApp.keyWindow?.screen, shelf: shelf)
            }
            if !session.authorized {
                FileActionButton(
                    tr("Allow screen capture", "Permitir captura de tela", "Permitir captura de pantalla"),
                    action: session.requestPermission
                )
            }
        }
    }

    private func scrolling(_ count: Int) -> some View {
        let maximum = ScrollingCapture.maximumFrames
        let adding = session.phase == .adding(count)
        return VStack(alignment: .leading, spacing: 8) {
            Text(tr(
                "Scrolling capture · \(count)/\(maximum) frames",
                "Captura com rolagem · \(count)/\(maximum) quadros",
                "Captura con desplazamiento · \(count)/\(maximum) fotogramas"
            )).font(Theme.title).monospacedDigit()
            Text(scrollHint(count, adding: adding)).secondaryText()
            HStack(spacing: 8) {
                FileActionButton(tr("Add frame", "Adicionar quadro", "Añadir fotograma"), action: session.addFrame)
                    .disabled(adding || session.limit != nil || count >= maximum)
                FileActionButton(tr("Stop & save", "Parar e salvar", "Detener y guardar")) { session.saveScroll(shelf: shelf) }
                    .disabled(adding || count < 2)
                cancelButton
            }
        }
    }

    private func scrollHint(_ count: Int, adding: Bool) -> String {
        if let limit = session.limit { return limit }
        if adding { return tr("Checking frame…", "Avaliando quadro…", "Comprobando fotograma…") }
        if count == 0 {
            return tr(
                "Add the first frame before scrolling. Add at least two to save a PNG.",
                "Adicione o primeiro quadro antes de rolar. Adicione pelo menos dois para salvar um PNG.",
                "Añade el primer fotograma antes de desplazarte. Añade al menos dos para guardar un PNG."
            )
        }
        return tr(
            "Scroll down about half the selected area, let it settle, then add a frame.",
            "Role para baixo cerca de metade da área, espere parar e adicione um quadro.",
            "Baja aproximadamente media área, espera que se estabilice y añade un fotograma."
        )
    }

    private var cancelButton: some View {
        FileActionButton(tr("Cancel", "Cancelar", "Cancelar"), action: session.cancel)
    }
}
