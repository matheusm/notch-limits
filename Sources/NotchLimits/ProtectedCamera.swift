import AVFoundation
import Combine

@MainActor
final class ProtectedCamera: ObservableObject {
    enum Phase {
        case unavailable, needsPermission, denied, requesting, ready, starting, running, failed
    }

    @Published private(set) var phase: Phase
    private let authorization: () -> AVAuthorizationStatus?
    private let request: () async -> Bool
    private let startCapture: () async -> Bool
    private let stopCapture: () -> Void
    private var operation = 0
    private var closed = false
    private var focused = true

    init(authorization: @escaping () -> AVAuthorizationStatus?,
         request: @escaping () async -> Bool,
         startCapture: @escaping () async -> Bool,
         stopCapture: @escaping () -> Void) {
        self.authorization = authorization
        self.request = request
        self.startCapture = startCapture
        self.stopCapture = stopCapture
        phase = Self.accessPhase(authorization())
    }

    func requestPermission() async {
        guard !closed, phase != .requesting, phase != .starting, phase != .running else { return }
        refreshPermission()
        guard phase == .needsPermission else { return }
        let current = operation
        phase = .requesting
        let granted = await request()
        guard current == operation else { return }
        phase = granted ? Self.accessPhase(authorization()) : .denied
    }

    func start() async {
        guard !closed, focused, phase != .requesting, phase != .starting, phase != .running else { return }
        refreshPermission()
        guard phase == .ready else { return }
        let current = operation
        phase = .starting
        let started = await startCapture()
        guard current == operation else { return }
        phase = started ? .running : .failed
    }

    func stop() {
        operation += 1
        if phase == .starting || phase == .running { stopCapture() }
        refreshPermission()
    }

    func close() {
        closed = true
        stop()
    }

    func setFocused(_ focused: Bool) {
        self.focused = focused
        if !focused, phase == .starting || phase == .running { stop() }
    }

    func captureFailed() {
        guard phase == .starting || phase == .running else { return }
        stop()
        phase = .failed
    }

    private func refreshPermission() {
        phase = Self.accessPhase(authorization())
    }

    private static func accessPhase(_ status: AVAuthorizationStatus?) -> Phase {
        switch status {
        case .none: .unavailable
        case .authorized: .ready
        case .notDetermined: .needsPermission
        default: .denied
        }
    }
}

/// Só a fila de captura configura a sessão. A camada de prévia a recebe na thread principal.
final class CameraCapture: @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "dev.martins.notchlimits.camera")

    @MainActor func model() -> ProtectedCamera {
        ProtectedCamera(
            authorization: {
                guard let purpose = Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") as? String,
                      !purpose.isEmpty else { return nil }
                return AVCaptureDevice.authorizationStatus(for: .video)
            },
            request: { await AVCaptureDevice.requestAccess(for: .video) },
            startCapture: { await self.start() },
            stopCapture: { self.stop() }
        )
    }

    private func start() async -> Bool {
        await withCheckedContinuation { response in
            queue.async { response.resume(returning: self.startOnQueue()) }
        }
    }

    private func startOnQueue() -> Bool {
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized,
              let camera = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: camera),
              session.canAddInput(input) else { return false }
        session.addInput(input)
        session.startRunning()
        if session.isRunning { return true }
        session.removeInput(input)
        return false
    }

    private func stop() {
        queue.async {
            self.session.stopRunning()
            for input in self.session.inputs { self.session.removeInput(input) }
        }
    }
}
