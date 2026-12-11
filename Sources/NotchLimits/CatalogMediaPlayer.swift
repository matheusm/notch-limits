import SwiftUI

struct CatalogNowPlaying: Equatable {
    let id: UUID
    let title: String
    let artist: String?
    let validUntil: ContinuousClock.Instant
    var symbol: String { "music.note" }
}

enum CatalogTransportAction: Hashable {
    case previous, pause, next

    var mediaAction: CatalogMediaAction {
        switch self {
        case .previous: .previous
        case .pause: .pause
        case .next: .next
        }
    }
}

@MainActor
final class CatalogMediaPlayer: ObservableObject {
    typealias Instant = ContinuousClock.Instant

    @Published private(set) var state: CatalogMediaState
    @Published private(set) var nowPlaying: CatalogNowPlaying?
    @Published private(set) var busy = false
    @Published private(set) var lyrics: Result<String, CatalogMediaFailure>?
    @Published private(set) var feedback: CatalogMediaFailure?
    @Published private var detailVisible = false

    private let backend: CatalogMediaBackend
    private let now: () -> Instant
    private let sleep: (Instant) async throws -> Void
    private(set) var source: CatalogMediaSource = .music
    private var enabled = false
    private var sessionActive = true
    private var upperSurfaceVisible = false
    private var manualVisible = false
    private var closed = false
    private var process: CatalogMediaProcess?
    private var stopWatching: (() -> Void)?
    private var poll: Task<Void, Never>?
    private var expiry: Task<Void, Never>?
    private var operation: (request: CatalogMediaRequest, validity: CatalogMediaValidity)?
    private var transportPresentation: UUID?
    private var readRequested = false
    private var suspended = false

    init(
        state: CatalogMediaState = .loading,
        backend: CatalogMediaBackend = .live,
        now: @escaping () -> Instant = { ContinuousClock.now },
        sleep: @escaping (Instant) async throws -> Void = { try await ContinuousClock().sleep(until: $0) }
    ) {
        self.state = state
        self.backend = backend
        self.now = now
        self.sleep = sleep
    }

    deinit {
        operation?.validity.invalidate()
        stopWatching?()
        poll?.cancel()
        expiry?.cancel()
    }

    var canControlNowPlaying: Bool {
        guard demanded, detailVisible, !busy, let sample = nowPlaying else { return false }
        return now() < sample.validUntil
    }

    private var demanded: Bool {
        !closed && sessionActive && enabled && source.bundleID != nil && (upperSurfaceVisible || detailVisible)
    }

    private var manual: Bool { demanded && detailVisible && manualVisible }

    func setPreferences(enabled: Bool, source: CatalogMediaSource) {
        guard self.enabled != enabled || self.source != source else { return }
        stopObserving(keepAuthorization: false)
        process = nil
        self.enabled = enabled
        self.source = source
        suspended = false
        feedback = nil
        lyrics = nil
        state = source.bundleID == nil ? .unavailable(.unsupported) : .loading
        reconcile()
    }

    func setPresentationDemand(upperSurfaceVisible: Bool, detailVisible: Bool) {
        guard self.upperSurfaceVisible != upperSurfaceVisible || self.detailVisible != detailVisible else { return }
        let observed = demanded
        let wasManual = manual
        self.upperSurfaceVisible = upperSurfaceVisible
        self.detailVisible = detailVisible
        if observed && !demanded {
            stopObserving(keepAuthorization: true)
        } else if !observed && demanded {
            suspended = false
            reconcile(refresh: true)
        } else if !detailVisible, case .command = operation?.request {
            operation?.validity.invalidate()
        }
        updateManualDemand(from: wasManual)
    }

    func setManualDemand(_ visible: Bool) {
        let wasManual = manual
        manualVisible = visible
        updateManualDemand(from: wasManual)
    }

    func setSessionActive(_ active: Bool) {
        guard sessionActive != active else { return }
        sessionActive = active
        guard active else {
            stopObserving(keepAuthorization: false)
            process = nil
            return
        }
        suspended = false
        reconcile(refresh: true)
    }

    func performNowPlaying(id: UUID, action: CatalogTransportAction, presentation: UUID? = nil) {
        guard canControlNowPlaying, let sample = nowPlaying, sample.id == id else { return }
        transportPresentation = presentation
        start(.command(action.mediaAction, requirePlaying: true), deadline: sample.validUntil)
    }

    func revokeTransport(from presentation: UUID) {
        if transportPresentation == presentation { operation?.validity.invalidate() }
    }

    func performManual(_ action: CatalogMediaAction, beforeAuthorization: () -> Void = {}) {
        guard manual, !busy else { return }
        switch action {
        case .read:
            feedback = nil
            reconcile(refresh: true)
        case .authorize:
            guard state == .unavailable(.needsPermission) else { return }
            start(.authorize, beforeStarting: beforeAuthorization)
        case .lyrics:
            guard source == .music, case .playing = state else { return }
            start(.command(action, requirePlaying: false))
        default:
            guard case .playing = state else { return }
            start(.command(action, requirePlaying: false))
        }
    }

    func closeLyrics() {
        lyrics = nil
    }

    func tearDown() {
        guard !closed else { return }
        closed = true
        stopObserving(keepAuthorization: false)
        process = nil
        state = .loading
        lyrics = nil
        feedback = nil
    }
}

private extension CatalogMediaPlayer {
    func stopObserving(keepAuthorization: Bool) {
        if !keepAuthorization || operation?.request != .authorize {
            operation?.validity.invalidate()
        }
        readRequested = false
        poll?.cancel()
        poll = nil
        stopWatching?()
        stopWatching = nil
        updatePlaying(nil)
        // Um estado manual antigo não pode autorizar ações ao reabrir.
        if operation?.request != .authorize || !keepAuthorization {
            if source.bundleID != nil { state = .loading }
            lyrics = nil
        }
    }

    func updateManualDemand(from wasManual: Bool) {
        if manual && !wasManual {
            if !suspended && process == nil { reconcile() }
            if suspended && state == .unavailable(.notRunning) { unavailableProcess() }
        } else if wasManual && !manual {
            switch operation?.request {
            case .read(includeManualDetails: true), .command(_, requirePlaying: false):
                operation?.validity.invalidate()
            default: break
            }
            if demanded { lyrics = nil }
        }
    }

    func reconcile(refresh: Bool = false) {
        guard demanded, let bundleID = source.bundleID else { return }
        if stopWatching == nil {
            stopWatching = backend.watch { [weak self] changedBundle in
                guard changedBundle == self?.source.bundleID else { return }
                self?.reconcile()
            }
        }
        let running = backend.running(bundleID)
        let selected = process.flatMap { previous in running.first { $0 == previous } }
            ?? (running.count == 1 ? running.first : nil)
        if selected != process {
            operation?.validity.invalidate()
            updatePlaying(nil)
            process = selected
            suspended = false
            lyrics = nil
            state = .loading
        } else if !refresh, selected != nil {
            return
        }
        guard selected != nil else {
            unavailableProcess(ambiguous: running.count > 1)
            return
        }
        suspended = false
        readRequested = true
        requestRead()
    }

    func unavailableProcess(ambiguous: Bool = false) {
        let installed = ambiguous || !manual || source.bundleID.map(backend.isInstalled) == true
        state = .unavailable(ambiguous ? .ambiguousProcess : installed ? .notRunning : .notInstalled)
        suspendPolling()
    }

    func requestRead() {
        guard demanded, !busy, !suspended, readRequested else { return }
        start(.read(includeManualDetails: manual))
    }

    func start(
        _ request: CatalogMediaRequest,
        deadline: Instant? = nil,
        beforeStarting: () -> Void = {}
    ) {
        guard !busy, let process else { return }
        let validity = CatalogMediaValidity()
        let access = backend.access
        let source = source
        let started = now()
        readRequested = false
        poll?.cancel()
        poll = nil
        operation = (request, validity)
        busy = true
        if case .command = request { feedback = nil }
        let authorizationOwner = request == .authorize ? self : nil
        beforeStarting()
        Task { [weak self] in
            let result: Result<CatalogMediaResponse, CatalogMediaFailure> = if validity.isValid {
                await access(source, process, request, validity, deadline)
            } else {
                .failure(.nothingPlaying)
            }
            (authorizationOwner ?? self)?.finished(result, request: request, validity: validity, started: started)
        }
    }

    func finished(
        _ result: Result<CatalogMediaResponse, CatalogMediaFailure>,
        request: CatalogMediaRequest,
        validity: CatalogMediaValidity,
        started: Instant
    ) {
        operation = nil
        transportPresentation = nil
        busy = false
        if validity.isValid {
            accept(result, request: request, started: started)
        }
        if readRequested {
            requestRead()
        } else if demanded && process != nil && !suspended {
            schedulePoll()
        }
    }

    func accept(
        _ result: Result<CatalogMediaResponse, CatalogMediaFailure>,
        request: CatalogMediaRequest,
        started: Instant
    ) {
        switch result {
        case .success(.playback(let playback, let playing)):
            show(playback, playing: playing, until: started + .seconds(10))
        case .success(.lyrics(let text)):
            lyrics = .success(text)
        case .success(.completed):
            suspended = false
            readRequested = demanded
        case .failure(let failure):
            failed(failure, request: request)
        }
    }

    func show(_ playback: CatalogMediaState, playing: Bool, until: Instant) {
        guard now() < until else {
            updatePlaying(nil)
            return
        }
        if case .playing(let track) = playback {
            if !track.sameTrack(as: state) { lyrics = nil }
            if playing {
                let sample = nowPlaying
                let id = sample.flatMap { now() < $0.validUntil ? $0.id : nil } ?? UUID()
                updatePlaying(CatalogNowPlaying(id: id, title: track.title, artist: track.subtitle, validUntil: until))
            } else {
                updatePlaying(nil)
            }
        } else {
            updatePlaying(nil)
            lyrics = nil
        }
        state = playback
    }

    func failed(_ failure: CatalogMediaFailure, request: CatalogMediaRequest) {
        switch failure {
        case .needsPermission, .denied, .needsBundle, .notRunning:
            suspendPolling()
            updatePlaying(nil)
            lyrics = nil
            if failure == .notRunning {
                unavailableProcess()
            } else {
                state = .unavailable(failure)
            }
        default:
            switch request {
            case .command(.lyrics, _): lyrics = .failure(failure)
            case .command:
                feedback = failure
                if failure == .nothingPlaying { updatePlaying(nil) }
                readRequested = demanded
            case .read, .authorize:
                updatePlaying(nil)
                lyrics = nil
                state = .unavailable(failure)
            }
        }
    }

    func suspendPolling() {
        suspended = true
        readRequested = false
        poll?.cancel()
        poll = nil
    }

    func schedulePoll() {
        let deadline = now() + .seconds(3)
        poll = Task { [weak self, sleep] in
            try? await sleep(deadline)
            guard let self, !Task.isCancelled else { return }
            if nowPlaying != nil { feedback = nil }
            readRequested = true
            requestRead()
        }
    }

    func updatePlaying(_ sample: CatalogNowPlaying?) {
        expiry?.cancel()
        expiry = nil
        if nowPlaying != sample { nowPlaying = sample }
        guard let sample else { return }
        expiry = Task { [weak self, sleep] in
            try? await sleep(sample.validUntil)
            guard let self, !Task.isCancelled, nowPlaying == sample else { return }
            if case .command(_, requirePlaying: true) = operation?.request {
                operation?.validity.invalidate()
            }
            state = .loading
            lyrics = nil
            updatePlaying(nil)
        }
    }
}

func mediaSeekPosition(_ position: TimeInterval, by offset: TimeInterval, duration: TimeInterval) -> TimeInterval? {
    guard position.isFinite, offset.isFinite, duration.isFinite, duration > 0 else { return nil }
    return min(duration, max(0, position + offset))
}
