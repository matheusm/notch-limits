import SwiftUI

@MainActor
final class TextToolsSession: ObservableObject {
    enum DictationPhase {
        case idle, requesting, recording, finishing
    }

    @Published var source = ""
    @Published var result = ""
    @Published private(set) var rewriteReady = false
    @Published private(set) var isRewriting = false
    @Published private(set) var rewriteError: String?
    @Published private(set) var selectedLocale: String
    @Published private(set) var speechAccess = TextDictation.Access.unavailable
    @Published private(set) var speechSupported = false
    @Published private(set) var dictationPhase = DictationPhase.idle
    @Published private(set) var speechError: String?
    @Published private(set) var transcript = ""

    let locales: [String]
    private let rewriteAvailable: () -> Bool
    private let generate: (String, TextRewrite) async throws -> String
    private let speech: TextDictation
    private var rewriting: Task<Void, Never>?
    private var permissionRequest: Task<Void, Never>?
    private var dictationID: UUID?
    private var timer: Task<Void, Error>?

    init(
        rewriteAvailable: @escaping () -> Bool = { TextRewrite.isAvailable },
        generate: @escaping (String, TextRewrite) async throws -> String = TextRewrite.generate,
        speech: TextDictation,
        preferredLocale: String = uiLocale.identifier
    ) {
        self.rewriteAvailable = rewriteAvailable
        self.generate = generate
        self.speech = speech
        locales = speech.locales.sorted { Self.localeName($0).localizedCompare(Self.localeName($1)) == .orderedAscending }
        let preferred = Locale(identifier: preferredLocale)
        selectedLocale = locales.first { Locale(identifier: $0).identifier(.bcp47) == preferred.identifier(.bcp47) }
            ?? locales.first { Locale(identifier: $0).language.languageCode == preferred.language.languageCode }
            ?? locales.first ?? preferredLocale
        refreshAvailability()
    }

    static func localeName(_ id: String) -> String { uiLocale.localizedString(forIdentifier: id) ?? id }

    var rewriteInput: String { source.trimmingCharacters(in: .whitespacesAndNewlines) }

    var canRewrite: Bool {
        rewriteReady && !isRewriting && !rewriteInput.isEmpty && !rewriteInputTooLong
    }

    var rewriteInputTooLong: Bool { rewriteInput.utf8.count > TextRewrite.inputLimit }

    func appendToSource(_ text: String) {
        guard !text.isEmpty else { return }
        source += (source.isEmpty || source.hasSuffix("\n") ? "" : "\n") + text
    }

    func refreshAvailability() {
        rewriteReady = rewriteAvailable()
        speechAccess = speech.access()
        speechSupported = speech.supportsLocale(selectedLocale)
    }

    @discardableResult
    func rewrite(_ action: TextRewrite) -> Task<Void, Never>? {
        rewriteReady = rewriteAvailable()
        guard canRewrite else { return nil }
        let text = rewriteInput
        let generate = generate
        isRewriting = true
        rewriteError = nil
        let task = Task { [weak self] in
            do {
                try Task.checkCancellation()
                let proposal = try await generate(text, action).trimmingCharacters(in: .whitespacesAndNewlines)
                try Task.checkCancellation()
                guard !proposal.isEmpty else { throw TextRewrite.Failure.emptyResult }
                self?.result = proposal
            } catch {
                guard !Task.isCancelled else { return }
                self?.rewriteError = (error as? TextRewrite.Failure)?.message ?? tr(
                    "Couldn’t rewrite this text. Try again.",
                    "Não foi possível reescrever. Tente novamente.",
                    "No se pudo reescribir el texto. Inténtalo de nuevo."
                )
            }
            self?.isRewriting = false
            self?.rewriting = nil
        }
        rewriting = task
        return task
    }

    func cancelRewrite() {
        rewriting?.cancel()
        rewriting = nil
        isRewriting = false
    }

    func selectLocale(_ id: String) {
        guard dictationPhase == .idle, locales.contains(id) else { return }
        selectedLocale = id
        speechSupported = speech.supportsLocale(id)
        speechError = nil
    }

    @discardableResult
    func requestPermissions() -> Task<Void, Never>? {
        speechAccess = speech.access()
        guard dictationPhase == .idle, speechAccess == .needsPermission else { return nil }
        speechError = nil
        dictationPhase = .requesting
        let request = speech.requestPermissions
        let task = Task { [weak self] in
            guard !Task.isCancelled else { return }
            await request()
            guard !Task.isCancelled else { return }
            self?.refreshAvailability()
            self?.dictationPhase = .idle
            self?.permissionRequest = nil
        }
        permissionRequest = task
        return task
    }

    func startDictation() {
        refreshAvailability()
        guard dictationPhase == .idle, speechAccess == .authorized, speechSupported else { return }
        let id = UUID()
        dictationID = id
        speechError = nil
        dictationPhase = .recording
        do {
            try speech.start(selectedLocale) { [weak self] event in self?.receive(event, id: id) }
            guard dictationID == id else { return }
            timer = Task { [weak self] in
                try await Task.sleep(for: .seconds(60))
                self?.stopDictation()
            }
        } catch {
            interruptDictation()
            speechError = tr("Couldn’t start on-device dictation. Check your microphone and try again.",
                             "Não foi possível iniciar o ditado local. Verifique seu microfone e tente novamente.",
                             "No se pudo iniciar el dictado local. Comprueba el micrófono e inténtalo de nuevo.")
        }
    }

    func stopDictation() {
        guard dictationPhase == .recording else { return }
        dictationPhase = .finishing
        timer?.cancel()
        let id = dictationID
        speech.stop()
        guard dictationID == id else { return }
        timer = Task { [weak self] in
            try await Task.sleep(for: .seconds(2))
            self?.interruptDictation()
        }
    }

    func interruptDictation() {
        guard dictationID != nil else { return }
        dictationID = nil
        timer?.cancel()
        timer = nil
        speech.cancel()
        appendToSource(transcript.trimmingCharacters(in: .whitespacesAndNewlines))
        transcript = ""
        dictationPhase = .idle
    }

    func close() {
        cancelRewrite()
        interruptDictation()
        permissionRequest?.cancel()
        permissionRequest = nil
        dictationPhase = .idle
    }

    private func receive(_ event: TextDictation.Event, id: UUID) {
        guard id == dictationID else { return }
        switch event {
        case .transcript(let text, let final):
            if !text.isEmpty { transcript = text }
            if final { interruptDictation() }
        case .failed:
            interruptDictation()
            speechError = tr(
                "Dictation ended early. You can start again.",
                "O ditado terminou antes da hora. Você pode tentar de novo.",
                "El dictado terminó antes de tiempo. Puedes volver a empezar."
            )
        }
    }
}
