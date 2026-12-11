import AVFoundation
import SwiftUI

@MainActor
struct CameraMicrophoneView: View {
    @ObservedObject var camera: ProtectedCamera
    let input: InputMute
    let capture: CameraCapture?
    @State private var microphone: InputMute.State?
    @State private var inputError = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(PresentationWindowKind.camera.title).font(Theme.title).accessibilityAddTraits(.isHeader)
            ZStack {
                if let capture {
                    CameraPreviewLayer(session: capture.session)
                        .accessibilityLabel(tr("Live preview", "Prévia ao vivo", "Vista previa en directo"))
                        .accessibilityHidden(camera.phase != .running)
                }
                if camera.phase != .running || capture == nil {
                    Rectangle().fill(Theme.ground)
                    Rectangle().fill(Theme.fill)
                    Image(systemName: "video.slash").foregroundStyle(Theme.dim).accessibilityHidden(true)
                }
            }
            .frame(height: 172)
            cameraControls
            Separator()
            microphoneControls
        }
        .onAppear { microphone = input.read() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.sessionDidResignActiveNotification)) { _ in
            camera.stop()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidSleepNotification)) { _ in
            camera.stop()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureSession.runtimeErrorNotification, object: capture?.session)
            .receive(on: RunLoop.main)) { _ in
            if capture != nil { camera.captureFailed() }
        }
    }

    private var cameraControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch camera.phase {
            case .unavailable:
                Text(tr(
                    "Camera preview requires the bundled app.",
                    "A prévia da câmera exige o app empacotado.",
                    "La vista previa de cámara requiere la app empaquetada."
                )).secondaryText()
            case .needsPermission:
                PresentationAction(tr("Allow camera access", "Permitir acesso à câmera", "Permitir acceso a la cámara")) {
                    Task { await camera.requestPermission() }
                }
            case .denied:
                Text(tr(
                    "Camera access is unavailable. Check System Settings → Privacy & Security → Camera, then reopen this window.",
                    "Acesso indisponível. Confira Ajustes do Sistema → Privacidade e Segurança → Câmera e reabra esta janela.",
                    "Acceso no disponible. Revisa Ajustes del Sistema → Privacidad y seguridad → Cámara y vuelve a abrir esta ventana."
                )).secondaryText()
            case .requesting:
                Text(tr("Waiting for macOS…", "Aguardando o macOS…", "Esperando a macOS…")).secondaryText()
            case .ready, .failed:
                PresentationAction(tr("Start preview", "Iniciar prévia", "Iniciar vista previa")) {
                    Task { await camera.start() }
                }
                if camera.phase == .failed {
                    WarningLine(tr(
                        "The camera could not start. Check that it is connected and available.",
                        "A câmera não iniciou. Confira se está conectada e disponível.",
                        "La cámara no se inició. Comprueba que está conectada y disponible."
                    ))
                }
            case .starting, .running:
                PresentationAction(tr("Stop preview", "Parar prévia", "Detener vista previa"), action: camera.stop)
            }
            Text(tr(
                "Video stays in this window. Preview stops when the window loses focus.",
                "O vídeo fica nesta janela. A prévia para quando a janela perde o foco.",
                "El vídeo se queda en esta ventana. La vista previa se detiene al perder el foco."
            )).secondaryText()
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var microphoneControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Tag(tr("Default input", "Entrada padrão", "Entrada predeterminada"))
                Spacer()
                IconButton("arrow.clockwise", label: tr("Refresh input", "Atualizar entrada", "Actualizar entrada")) {
                    microphone = input.read()
                    inputError = false
                }
            }
            Text(tr(
                "Mute affects this input device across apps.",
                "O silêncio da entrada afeta os apps que usam este dispositivo.",
                "Silenciar afecta a las apps que usan este dispositivo de entrada."
            )).secondaryText()
            if let microphone {
                let status = microphone.muted
                    ? tr("Muted", "Silenciado", "Silenciado")
                    : tr("Unmuted", "Com som", "Con sonido")
                Text(status).font(Theme.body)
                if microphone.canSet {
                    let action = microphone.muted
                        ? tr("Unmute input", "Reativar entrada", "Reactivar entrada")
                        : tr("Mute input", "Silenciar entrada", "Silenciar entrada")
                    PresentationAction(action) { changeInput(microphone) }
                }
            }
            if microphone?.canSet != true {
                Text(tr(
                    "This input offers no macOS mute control.",
                    "Esta entrada não oferece controle de silêncio pelo macOS.",
                    "Esta entrada no ofrece control de silencio en macOS."
                )).secondaryText()
            }
            if inputError {
                WarningLine(tr(
                    "Input mute did not change. Check the device and try again.",
                    "O silêncio não mudou. Confira o dispositivo e tente de novo.",
                    "El silencio no cambió. Comprueba el dispositivo e inténtalo de nuevo."
                ))
            }
        }
    }

    private func changeInput(_ previous: InputMute.State) {
        let mute = !previous.muted
        let changed = input.setMuted(mute, expected: previous)
        microphone = input.read()
        inputError = !changed || microphone?.device != previous.device || microphone?.muted != mute
    }
}

private struct CameraPreviewLayer: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> CameraLayerView {
        let view = CameraLayerView()
        view.preview.session = session
        view.preview.videoGravity = .resizeAspect
        return view
    }

    func updateNSView(_ view: CameraLayerView, context: Context) {}
}

private final class CameraLayerView: NSView {
    let preview = AVCaptureVideoPreviewLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.addSublayer(preview)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("CameraLayerView requires programmatic initialization") }

    override func layout() {
        super.layout()
        preview.frame = bounds
    }
}
