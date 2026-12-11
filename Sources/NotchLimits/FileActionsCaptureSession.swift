import AppKit
import Combine

@MainActor
final class FileActionsCaptureSession: ObservableObject {
    enum Phase: Equatable {
        case idle, choosing, selecting, starting, recording, finishing, scrolling(Int), adding(Int), saving

        var keepsControlsVisible: Bool {
            switch self {
            case .recording, .starting, .finishing, .scrolling, .adding: return true
            default: return false
            }
        }
    }

    @Published private(set) var phase: Phase
    @Published private(set) var authorized: Bool
    @Published private(set) var error: String?
    @Published private(set) var output: URL?
    @Published private(set) var limit: String?
    private var task: Task<Void, Never>?
    private var stopRecording: (() -> Void)?
    private var region: FileActionsCapture.Region?
    private var destination: URL?
    private var stitch = ScrollingCapture()
    private var deadline: Task<Void, Never>?
    static let scrollSeconds = 180
    static let videoSeconds = 60

    init(phase: Phase = .idle, authorized: Bool = false) {
        self.phase = phase
        self.authorized = authorized
    }

    func requestPermission() {
        guard phase == .idle else { return }
        authorized = CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess()
        error = authorized ? nil : FileActionsCapture.permissionHint
    }

    func start(_ action: FileAction, screen: NSScreen?, shelf: FileShelf) {
        guard phase == .idle else { return }
        clearFeedback()
        authorized = CGPreflightScreenCaptureAccess()
        guard authorized else {
            error = FileActionsCapture.permissionHint
            return
        }
        perform(.choosing) { [self] in
            guard let folder = await FileActions.chooseOutputFolder() else { return .idle }
            try Task.checkCancellation()
            let output = folder.appendingPathComponent(try outputName(for: action))
            switch action {
            case .scrollCapture: return try await beginScroll(output)
            case .recordScreen: try await record(on: screen, to: output)
            case .capture:
                phase = .selecting
                guard try await FileActionsCapture.saveRegion(to: output) else { return .idle }
            default: throw FileActionError.invalidInput
            }
            accept(output, shelf: shelf)
            return .idle
        }
    }

    func stopVideo() {
        guard phase == .recording else { return }
        phase = .finishing
        stopRecording?()
    }

    func addFrame() {
        guard case let .scrolling(count) = phase, let region, limit == nil, count < ScrollingCapture.maximumFrames else { return }
        perform(.adding(count), recover: .scrolling(count)) { [self] in
            let frame = try await region.capture()
            let previous = stitch
            do {
                let updated = try await Task.detached(priority: .userInitiated) {
                    var updated = previous
                    try updated.append(frame)
                    return updated
                }.value
                try Task.checkCancellation()
                guard limit == nil else { return .scrolling(count) }
                stitch = updated
                if updated.count == ScrollingCapture.maximumFrames { reachImageLimit() }
                return .scrolling(updated.count)
            } catch ScrollingCaptureError.limit {
                reachImageLimit()
                return .scrolling(count)
            }
        }
    }

    func saveScroll(shelf: FileShelf) {
        guard case .scrolling = phase, stitch.count >= 2, let destination else { return }
        let accepted = stitch
        perform(.saving, recover: .scrolling(accepted.count)) { [self] in
            try await Task.detached(priority: .userInitiated) {
                try FileActionsCapture.save(accepted.render(), to: destination)
            }.value
            accept(destination, shelf: shelf)
            return .idle
        }
    }

    func cancel() {
        guard phase != .saving, phase != .finishing else { return }
        if let task {
            task.cancel()
            phase = .finishing
        } else {
            discardScroll()
            phase = .idle
            clearFeedback()
        }
    }

    func clearFeedback() {
        guard phase == .idle else { return }
        error = nil
        output = nil
    }

    private func beginScroll(_ output: URL) async throws -> Phase {
        phase = .selecting
        guard let region = try await FileActionsCapture.selectRegion() else { return .idle }
        // A captura em pixels nativos conserva a sobreposição quando a rolagem muda a fase de redimensionamento.
        guard ScrollingCapture.accepts(width: region.width, height: region.height) else { throw ScrollingCaptureError.region }
        try Task.checkCancellation()
        self.region = region
        destination = output
        deadline = Task {
            guard (try? await Task.sleep(for: .seconds(Self.scrollSeconds))) != nil else { return }
            if limit == nil {
                limit = tr(
                    "Time limit reached. Save the accepted frames or cancel.",
                    "Tempo esgotado. Salve os quadros aceitos ou cancele.",
                    "Se agotó el tiempo. Guarda los fotogramas aceptados o cancela."
                )
            }
        }
        return .scrolling(0)
    }

    private func reachImageLimit() {
        limit = ScrollingCaptureError.limit.localizedDescription
        deadline?.cancel()
        deadline = nil
    }

    private func discardScroll() {
        deadline?.cancel()
        deadline = nil
        destination = nil
        region = nil
        stitch = ScrollingCapture()
        limit = nil
    }

    private func record(on screen: NSScreen?, to output: URL) async throws {
        guard #available(macOS 15.0, *), let screen else { throw FileActionError.unavailable }
        phase = .starting
        let filter = try await FileActionsCapture.displayFilter(for: screen)
        let recording = FileActionsRecording()
        stopRecording = recording.stop
        defer { stopRecording = nil }
        try await recording.record(filter: filter, to: output) {
            phase = .recording
        } onStop: {
            phase = .finishing
        }
    }

    private func outputName(for action: FileAction) throws -> String {
        let suffix = UUID().uuidString.prefix(8)
        switch action {
        case .capture: return "Screenshot-\(suffix).png"
        case .recordScreen: return "Recording-\(suffix).mp4"
        case .scrollCapture: return "Scroll-Capture-\(suffix).png"
        default: throw FileActionError.invalidInput
        }
    }

    private func accept(_ url: URL, shelf: FileShelf) {
        output = url
        shelf.add([url])
    }

    private func perform(_ start: Phase, recover: Phase = .idle, operation: @escaping @MainActor () async throws -> Phase) {
        phase = start
        error = nil
        task = Task {
            defer {
                task = nil
                if phase == .idle { discardScroll() }
            }
            do {
                let next = try await operation()
                try Task.checkCancellation()
                phase = next
            } catch {
                phase = Task.isCancelled ? .idle : recover
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }
}
