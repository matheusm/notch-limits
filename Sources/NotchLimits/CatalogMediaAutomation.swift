import AppKit
import CoreServices

enum CatalogMediaSource: String, CaseIterable {
    case music, spotify, local, youtubeMusic

    var name: String {
        switch self {
        case .music: "Apple Music"
        case .spotify: "Spotify"
        case .local: tr("Local audio", "Áudio local", "Audio local")
        case .youtubeMusic: "YouTube Music"
        }
    }

    var bundleID: String? {
        switch self {
        case .music: "com.apple.Music"
        case .spotify: "com.spotify.client"
        case .local, .youtubeMusic: nil
        }
    }
}

enum CatalogMediaAction: Equatable {
    case read, authorize, play, pause, previous, next, lyrics
    case playerVolume(Int32)
}

struct CatalogTrack: Equatable {
    let title: String
    let subtitle: String?
    let active: Bool
    var volume: Int32?

    func sameTrack(as state: CatalogMediaState) -> Bool {
        guard case .playing(let other) = state else { return false }
        return title == other.title && subtitle == other.subtitle
    }
}

enum CatalogMediaFailure: Error, Equatable {
    case unsupported, notInstalled, notRunning, ambiguousProcess, needsPermission, denied, nothingPlaying, noLyrics, needsBundle
    case failed(OSStatus)

    init(status: OSStatus) {
        switch status {
        case OSStatus(procNotFound): self = .notRunning
        case OSStatus(errAEEventWouldRequireUserConsent): self = .needsPermission
        case OSStatus(errAEEventNotPermitted): self = .denied
        case OSStatus(errAENoSuchObject): self = .nothingPlaying
        default: self = .failed(status)
        }
    }

    var message: String {
        switch self {
        case .unsupported:
            tr("This source doesn't expose playback controls to Notch Limits.",
               "Esta fonte não oferece controles de reprodução ao Notch Limits.",
               "Esta fuente no ofrece controles de reproducción a Notch Limits.")
        case .notInstalled:
            tr("The desktop app isn't installed.", "O app para Mac não está instalado.", "La app para Mac no está instalada.")
        case .notRunning:
            tr("Open the app to see its playback.", "Abra o app para ver a reprodução.", "Abre la app para ver la reproducción.")
        case .ambiguousProcess:
            tr("More than one instance of the player is running.",
               "Há mais de uma instância do player em execução.",
               "Hay más de una instancia del reproductor en ejecución.")
        case .needsPermission:
            tr(
                "Allow Automation to read and control playback.",
                "Autorize a Automação para ler e controlar a reprodução.",
                "Autoriza Automatización para leer y controlar la reproducción."
            )
        case .denied:
            tr("Allow access in System Settings › Privacy & Security › Automation.",
               "Autorize em Ajustes do Sistema › Privacidade e Segurança › Automação.",
               "Autoriza en Ajustes del Sistema › Privacidad y seguridad › Automatización.")
        case .nothingPlaying:
            tr("No current track.", "Nenhuma faixa atual.", "No hay ninguna pista actual.")
        case .noLyrics:
            tr("This track doesn't expose lyrics.", "Esta faixa não disponibiliza letras.", "Esta pista no ofrece letra.")
        case .needsBundle:
            tr(
                "Automation requires the bundled app.",
                "A Automação requer o app empacotado.",
                "Automatización requiere el paquete de la app."
            )
        case .failed(let code):
            tr(
                "Playback access failed (\(code)).",
                "Falha ao acessar a reprodução (\(code)).",
                "Error al acceder a la reproducción (\(code))."
            )
        }
    }
}

enum CatalogMediaState: Equatable {
    case loading, playing(CatalogTrack), lyrics(String), unavailable(CatalogMediaFailure)
}

struct CatalogMediaProcess: Equatable {
    let pid: pid_t
    let identity: NSObject

    func isRunning(bundleID: String) -> Bool {
        guard let app = identity as? NSRunningApplication, !app.isTerminated else { return false }
        let current = NSRunningApplication(processIdentifier: pid)
        return current?.bundleIdentifier == bundleID && current?.isTerminated == false && current?.isEqual(app) == true
    }
}

enum CatalogMediaRequest: Equatable {
    case read(includeManualDetails: Bool)
    case authorize
    case command(CatalogMediaAction, requirePlaying: Bool)
}

enum CatalogMediaResponse: Equatable {
    case playback(CatalogMediaState, playing: Bool)
    case lyrics(String)
    case completed
}

final class CatalogMediaValidity: @unchecked Sendable {
    private let lock = NSLock()
    private var valid = true

    var isValid: Bool { lock.withLock { valid } }

    func invalidate() {
        lock.withLock { valid = false }
    }
}

struct CatalogMediaBackend {
    typealias Access = @MainActor (
        CatalogMediaSource, CatalogMediaProcess, CatalogMediaRequest, CatalogMediaValidity, ContinuousClock.Instant?
    ) async -> Result<CatalogMediaResponse, CatalogMediaFailure>

    let running: (String) -> [CatalogMediaProcess]
    let isInstalled: (String) -> Bool
    let watch: (@escaping @MainActor (String) -> Void) -> () -> Void
    let access: Access

    static let live = Self(
        running: { bundleID in
            NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).compactMap { app in
                guard !app.isTerminated, app.processIdentifier > 0 else { return nil }
                return CatalogMediaProcess(pid: app.processIdentifier, identity: app)
            }
        },
        isInstalled: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil },
        watch: { update in
            let center = NSWorkspace.shared.notificationCenter
            let names = [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification]
            let tokens = names.map { name in
                center.addObserver(forName: name, object: nil, queue: .main) { notification in
                    let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                    guard let bundleID = app?.bundleIdentifier else { return }
                    Task { @MainActor in update(bundleID) }
                }
            }
            return { tokens.forEach(center.removeObserver) }
        },
        access: CatalogMediaAutomation.access
    )
}

enum CatalogMediaAutomation {
    static func access(
        _ source: CatalogMediaSource,
        _ process: CatalogMediaProcess,
        _ request: CatalogMediaRequest,
        _ validity: CatalogMediaValidity,
        _ deadline: ContinuousClock.Instant?
    ) async -> Result<CatalogMediaResponse, CatalogMediaFailure> {
        guard let bundleID = source.bundleID else { return .failure(.unsupported) }
        let bundled = Bundle.main.object(forInfoDictionaryKey: "NSAppleEventsUsageDescription") != nil
        return await Task.detached(priority: .userInitiated) {
            do {
                // O PID evita relançar um app que encerrou durante o envio.
                let target = NSAppleEventDescriptor(processIdentifier: process.pid)
                let validate = {
                    guard validity.isValid else { throw CatalogMediaFailure.nothingPlaying }
                    guard process.isRunning(bundleID: bundleID) else { throw CatalogMediaFailure.notRunning }
                    guard validity.isValid, deadline.map({ ContinuousClock.now < $0 }) ?? true else {
                        throw CatalogMediaFailure.nothingPlaying
                    }
                }
                let result = try run(
                    source,
                    request,
                    validate: {
                        guard bundled else { throw CatalogMediaFailure.needsBundle }
                        try validate()
                    },
                    permission: { prompt in try permission(to: target, prompt: prompt) },
                    events: CatalogMediaEvents { suite, verb, object, value in
                        let event = makeEvent(suite, verb, to: target, object: object, value: value)
                        try validate()
                        return try send(event)
                    }
                )
                try validate()
                return .success(result)
            } catch let failure as CatalogMediaFailure {
                return .failure(failure)
            } catch {
                return .failure(CatalogMediaFailure(status: OSStatus((error as NSError).code)))
            }
        }.value
    }

    static func run(
        _ source: CatalogMediaSource,
        _ request: CatalogMediaRequest,
        validate: () throws -> Void,
        permission: (Bool) throws -> Void,
        events: CatalogMediaEvents
    ) throws -> CatalogMediaResponse {
        try validate()
        try permission(request == .authorize)
        try validate()
        switch request {
        case .authorize: return .completed
        case .read(let manual): return try events.playbackState(includeManualDetails: manual)
        case .command(let action, let requirePlaying):
            return try events.perform(action, source: source, requirePlaying: requirePlaying)
        }
    }

    private static func permission(to target: NSAppleEventDescriptor, prompt: Bool) throws {
        guard let descriptor = target.aeDesc else { throw CatalogMediaFailure.notRunning }
        let status = AEDeterminePermissionToAutomateTarget(descriptor, typeWildCard, typeWildCard, prompt)
        guard status == noErr else { throw CatalogMediaFailure(status: status) }
    }

    static let sendOptions = NSAppleEventDescriptor.SendOptions(
        rawValue: UInt(kAEWaitReply | kAENeverInteract | kAEDontRecord | kAEDoNotPromptForUserConsent)
    )

    private static func makeEvent(
        _ suite: String,
        _ verb: String,
        to target: NSAppleEventDescriptor,
        object: NSAppleEventDescriptor?,
        value: NSAppleEventDescriptor?
    ) -> NSAppleEventDescriptor {
        let event = NSAppleEventDescriptor(
            eventClass: mediaEventCode(suite),
            eventID: mediaEventCode(verb),
            targetDescriptor: target,
            returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )
        if let object { event.setParam(object, forKeyword: keyDirectObject) }
        if let value { event.setParam(value, forKeyword: keyAEData) }
        return event
    }

    private static func send(_ event: NSAppleEventDescriptor) throws -> NSAppleEventDescriptor {
        let reply = try event.sendEvent(options: sendOptions, timeout: 1.5)
        if let status = reply.paramDescriptor(forKeyword: keyErrorNumber)?.int32Value, status != noErr {
            throw CatalogMediaFailure(status: status)
        }
        return reply.paramDescriptor(forKeyword: keyDirectObject) ?? .null()
    }
}

struct CatalogMediaEvents {
    var send: (String, String, NSAppleEventDescriptor?, NSAppleEventDescriptor?) throws -> NSAppleEventDescriptor

    func perform(
        _ action: CatalogMediaAction,
        source: CatalogMediaSource,
        requirePlaying: Bool
    ) throws -> CatalogMediaResponse {
        if requirePlaying, try phase() != .playing { throw CatalogMediaFailure.nothingPlaying }
        let suite = source == .music ? "hook" : "spfy"
        switch action {
        case .play: _ = try send(suite, "Play", nil, nil)
        case .pause: _ = try send(suite, "Paus", nil, nil)
        case .previous: _ = try send(suite, "Prev", nil, nil)
        case .next: _ = try send(suite, "Next", nil, nil)
        case .playerVolume(let volume):
            guard (0...100).contains(volume) else { throw CatalogMediaFailure.failed(OSStatus(paramErr)) }
            _ = try send("core", "setd", catalogMediaProperty("pVol"), NSAppleEventDescriptor(int32: volume))
        case .lyrics: return try lyrics(for: source)
        case .read, .authorize: throw CatalogMediaFailure.unsupported
        }
        return .completed
    }

    func playbackState(includeManualDetails: Bool) throws -> CatalogMediaResponse {
        let phase = try phase()
        guard phase == .playing || includeManualDetails else {
            return .playback(.unavailable(.nothingPlaying), playing: false)
        }
        let track = try catalogMediaProperty("pTrk")
        guard let name = try text(read("pnam", of: track)) else { throw CatalogMediaFailure.nothingPlaying }
        let artist = try optionalProperty("pArt", of: track).flatMap(text)
        let volume = includeManualDetails ? try playerVolume() : nil
        let value = CatalogTrack(title: name, subtitle: artist, active: phase != .idle, volume: volume)
        return .playback(.playing(value), playing: phase == .playing)
    }

    private enum Phase { case playing, seeking, idle }

    private func phase() throws -> Phase {
        switch try read("pPlS").enumCodeValue {
        case mediaEventCode("kPSP"): .playing
        case mediaEventCode("kPSF"), mediaEventCode("kPSR"): .seeking
        case mediaEventCode("kPSp"), mediaEventCode("kPSS"): .idle
        default: throw CatalogMediaFailure.failed(OSStatus(errAEWrongDataType))
        }
    }

    private func lyrics(for source: CatalogMediaSource) throws -> CatalogMediaResponse {
        guard source == .music else { throw CatalogMediaFailure.unsupported }
        let track = try catalogMediaProperty("pTrk")
        guard let value = try text(read("pLyr", of: track)) else { throw CatalogMediaFailure.noLyrics }
        return .lyrics(String(value.prefix(12_000)))
    }

    private func playerVolume() throws -> Int32? {
        guard let volume = try optionalProperty("pVol"), !isMissing(volume) else { return nil }
        guard let percent = volume.coerce(toDescriptorType: typeSInt32)?.int32Value,
              (0...100).contains(percent) else {
            throw CatalogMediaFailure.failed(OSStatus(errAEWrongDataType))
        }
        return percent
    }

    private func text(_ descriptor: NSAppleEventDescriptor) throws -> String? {
        guard !isMissing(descriptor) else { return nil }
        let stringTypes = [OSType(typeUnicodeText), OSType(typeUTF16ExternalRepresentation), OSType(typeUTF8Text), OSType(typeChar)]
        guard stringTypes.contains(descriptor.descriptorType), let value = descriptor.stringValue else {
            throw CatalogMediaFailure.failed(OSStatus(errAEWrongDataType))
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func isMissing(_ descriptor: NSAppleEventDescriptor) -> Bool {
        let type = descriptor.descriptorType
        let missing = mediaEventCode("msng")
        return type == typeNull || type == missing || (type == typeType && descriptor.typeCodeValue == missing)
    }

    private func optionalProperty(
        _ name: String,
        of container: NSAppleEventDescriptor = .null()
    ) throws -> NSAppleEventDescriptor? {
        do {
            return try read(name, of: container)
        } catch CatalogMediaFailure.nothingPlaying {
            return nil
        } catch CatalogMediaFailure.failed(let code) where code == OSStatus(errAEEventNotHandled) {
            return nil
        }
    }

    private func read(_ name: String, of container: NSAppleEventDescriptor = .null()) throws -> NSAppleEventDescriptor {
        try send("core", "getd", catalogMediaProperty(name, of: container), nil)
    }
}

func catalogMediaProperty(_ name: String, of container: NSAppleEventDescriptor = .null()) throws -> NSAppleEventDescriptor {
    let key = NSAppleEventDescriptor(typeCode: mediaEventCode(name))
    guard var object = container.aeDesc?.pointee, var property = key.aeDesc?.pointee else {
        throw CatalogMediaFailure.failed(OSStatus(errAECoercionFail))
    }
    var result = AEDesc()
    let status = CreateObjSpecifier(cProperty, &object, OSType(formPropertyID), &property, false, &result)
    guard status == noErr else { throw CatalogMediaFailure.failed(OSStatus(status)) }
    return NSAppleEventDescriptor(aeDescNoCopy: &result)
}

private func mediaEventCode(_ name: String) -> OSType {
    name.utf8.reduce(0) { ($0 << 8) | OSType($1) }
}
