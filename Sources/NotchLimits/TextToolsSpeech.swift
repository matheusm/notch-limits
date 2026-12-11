import AVFoundation
import Speech

@MainActor
struct TextDictation {
    enum Access {
        case unavailable, needsPermission, denied, authorized
    }

    enum Event {
        case transcript(String, final: Bool)
        case failed
    }

    let locales: [String]
    let access: () -> Access
    let supportsLocale: (String) -> Bool
    let requestPermissions: () async -> Void
    let start: (String, @escaping (Event) -> Void) throws -> Void
    let stop: () -> Void
    let cancel: () -> Void

    static func system() -> Self {
        let speech = TextSpeechCapture()
        return Self(
            locales: SFSpeechRecognizer.supportedLocales().map(\.identifier),
            access: TextSpeechCapture.access,
            supportsLocale: { TextSpeechCapture.localRecognizer($0) != nil },
            requestPermissions: TextSpeechCapture.requestPermissions,
            start: speech.start,
            stop: speech.stopAudio,
            cancel: speech.cancel
        )
    }
}

@MainActor
private final class TextSpeechCapture {
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?

    static func localRecognizer(_ id: String) -> SFSpeechRecognizer? {
        let locale = Locale(identifier: id)
        // O Speech pode escolher o idioma do teclado quando o idioma pedido não é aceito.
        guard let recognizer = SFSpeechRecognizer(locale: locale),
              recognizer.locale.identifier(.bcp47) == locale.identifier(.bcp47),
              recognizer.supportsOnDeviceRecognition else { return nil }
        return recognizer
    }

    static func access() -> TextDictation.Access {
        // Executáveis avulsos não carregam o Info.plist exigido pelo macOS.
        guard Bundle.main.object(forInfoDictionaryKey: "NSSpeechRecognitionUsageDescription") is String,
              Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") is String else { return .unavailable }
        let mic = AVCaptureDevice.authorizationStatus(for: .audio)
        let speech = SFSpeechRecognizer.authorizationStatus()
        if mic == .denied || mic == .restricted || speech == .denied || speech == .restricted { return .denied }
        if mic == .authorized && speech == .authorized { return .authorized }
        if mic == .notDetermined || speech == .notDetermined { return .needsPermission }
        return .unavailable
    }

    static func requestPermissions() async {
        guard access() == .needsPermission else { return }
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            guard await AVCaptureDevice.requestAccess(for: .audio) else { return }
        }
        guard !Task.isCancelled, AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
              SFSpeechRecognizer.authorizationStatus() == .notDetermined else { return }
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { _ in continuation.resume() }
        }
    }

    func start(locale: String, update: @escaping (TextDictation.Event) -> Void) throws {
        guard Self.access() == .authorized,
              let recognizer = Self.localRecognizer(locale), recognizer.isAvailable else { throw Failure.unavailable }
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw Failure.unavailable }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.taskHint = .dictation
        self.engine = engine
        self.request = request
        self.recognizer = recognizer
        input.installTap(onBus: 0, bufferSize: 1_024, format: format) { buffer, _ in request.append(buffer) }
        do {
            try engine.start()
        } catch {
            cancel()
            throw error
        }

        recognizer.queue = .main
        task = recognizer.recognitionTask(with: request) { result, error in
            MainActor.assumeIsolated {
                if let result { update(.transcript(result.bestTranscription.formattedString, final: result.isFinal)) }
                if error != nil { update(.failed) }
            }
        }
    }

    func stopAudio() {
        guard let engine else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        self.engine = nil
        request?.endAudio()
        request = nil
    }

    func cancel() {
        stopAudio()
        task?.cancel()
        task = nil
        recognizer = nil
    }

    private enum Failure: Error {
        case unavailable
    }
}
