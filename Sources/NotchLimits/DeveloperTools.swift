import AppKit
import SwiftUI

@MainActor
final class DeveloperTools: ObservableObject {
    static let preferenceKey = "developerTools"

    enum Area {
        case tokens, homebrew, ports, completion, terminal
    }

    enum Reading {
        case tokens([DeveloperTokenSource: DeveloperTokenTotal])
        case packages([DeveloperInspection.Package])
        case ports([DeveloperInspection.Listener])
        case terminal([DeveloperInspection.TerminalProcess])
        case unavailable
    }

    enum Completion: Equatable {
        case idle, waiting, finished(UInt8), expired, unavailable
    }

    @Published private(set) var area: Area?
    @Published private(set) var reading: Reading?
    @Published private(set) var completion = Completion.idle
    @Published private(set) var notificationAllowed: Bool?
    @Published private(set) var terminalUnavailable = false
    @Published private(set) var readingInProgress = false
    private var sampleID = UUID()
    private let watchRoot: URL
    private let subscribe: (DeveloperCommandDirectory, @escaping @MainActor () -> Void) -> DeveloperCommandWatch?
    private let now: () -> ContinuousClock.Instant
    private let schedule: InboxSchedule
    private var ticket: CommandTicket?
    private var resultID: UUID?
    private var cancelDeadline: (() -> Void)?
    private weak var inbox: ProtectedTools?
    private var permission: Task<Void, Never>?

    private struct CommandTicket {
        let id: UUID
        let directory: DeveloperCommandDirectory
        let deadline: ContinuousClock.Instant
        let watch: DeveloperCommandWatch
    }

    init(
        watchRoot: URL = FileManager.default.temporaryDirectory,
        subscribe: ((DeveloperCommandDirectory, @escaping @MainActor () -> Void) -> DeveloperCommandWatch?)? = nil,
        now: @escaping () -> ContinuousClock.Instant = { .now },
        schedule: InboxSchedule? = nil
    ) {
        self.watchRoot = watchRoot
        self.subscribe = subscribe ?? DeveloperCommandWatch.subscribe
        self.now = now
        self.schedule = schedule ?? scheduleInboxDeadline
    }

    func useInbox(_ inbox: ProtectedTools) { self.inbox = inbox }

    func select(_ selection: Area, accounts: [Account], geminiRoot: URL? = nil) async {
        guard !readingInProgress else { return }
        let id = UUID()
        sampleID = id
        area = area == selection ? nil : selection
        reading = nil
        guard area != nil, selection != .completion else { return }
        readingInProgress = true
        let result = await Task.detached(priority: .utility) {
            Self.read(selection, accounts: accounts, geminiRoot: geminiRoot)
        }.value
        readingInProgress = false
        if sampleID == id { reading = result }
    }

    nonisolated private static func read(_ area: Area, accounts: [Account], geminiRoot: URL?) -> Reading {
        switch area {
        case .tokens:
            let totals = if let geminiRoot {
                DeveloperTokenHistory.scan(accounts: accounts, geminiRoot: geminiRoot)
            } else {
                DeveloperTokenHistory.scan(accounts: accounts)
            }
            return .tokens(totals)
        case .homebrew:
            return .packages(DeveloperInspection.packages())
        case .ports:
            guard let listeners = try? DeveloperInspection.listeningTCP() else { return .unavailable }
            return .ports(listeners)
        case .terminal:
            guard let terminals = try? DeveloperInspection.terminalProcesses() else { return .unavailable }
            return .terminal(terminals)
        case .completion:
            return .unavailable
        }
    }

    func reset() {
        sampleID = UUID()
        area = nil
        reading = nil
        stopWatching()
        permission?.cancel()
        permission = nil
        notificationAllowed = nil
        terminalUnavailable = false
    }

    func openTerminal(beforeOpening: () -> Void) {
        beforeOpening()
        terminalUnavailable = false
        let terminal = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app", isDirectory: true)
        Task {
            do {
                _ = try await NSWorkspace.shared.openApplication(at: terminal, configuration: NSWorkspace.OpenConfiguration())
            } catch {
                terminalUnavailable = true
            }
        }
    }

    func requestCompletionNotifications() {
        guard permission == nil else { return }
        permission = Task {
            let allowed = await SystemNotifications.shared.requestPermission()
            guard !Task.isCancelled else { return }
            notificationAllowed = allowed
            permission = nil
        }
    }

    func startWatching() -> String? {
        guard ticket == nil else { return nil }
        forgetResult()
        let id = UUID()
        let path = watchRoot.appendingPathComponent("notch-done-\(id.uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(
                at: path, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
            )
        } catch {
            completion = .unavailable
            return nil
        }

        guard let directory = DeveloperCommandDirectory(path) else {
            completion = .unavailable
            return nil
        }
        guard let watch = subscribe(directory, { [weak self] in
            guard let self, ticket?.id == id else { return }
            reconcileCommand()
        }) else {
            directory.removeOwnedFiles()
            completion = .unavailable
            return nil
        }
        let deadline = now() + .seconds(8 * 3_600)
        ticket = CommandTicket(id: id, directory: directory, deadline: deadline, watch: watch)
        completion = .waiting
        cancelDeadline = schedule(deadline) { [weak self] in
            guard let self, ticket?.id == id else { return }
            reconcileCommand()
        }
        reconcileCommand()
        return ticket == nil ? nil : Self.shellFunction(directory: directory.url)
    }

    func stopWatching() {
        releaseTicket()
        forgetResult()
        completion = .idle
    }

    func reconcileCommand() {
        guard let ticket else { return }
        if now() >= ticket.deadline {
            finish(.expired)
        } else if !ticket.directory.isCurrent {
            finish(.unavailable)
        } else if let result = ticket.watch.read() {
            finish(.finished(result))
        }
    }

    func showCommandResult(ticketID: UUID) -> Bool {
        guard resultID == ticketID else { return false }
        sampleID = UUID()
        area = .completion
        reading = nil
        return true
    }

    private func forgetResult() {
        guard let resultID else { return }
        self.resultID = nil
        inbox?.invalidateInboxEvent(resultID.uuidString)
    }

    private func releaseTicket() {
        let old = ticket
        ticket = nil
        cancelDeadline?()
        cancelDeadline = nil
        old?.directory.removeOwnedFiles()
        old?.watch.cancel()
    }

    private func finish(_ result: Completion) {
        guard let id = ticket?.id else { return }
        let instant = now()
        releaseTicket()
        completion = result
        guard case let .finished(code) = result else { return }
        resultID = id
        let title = tr("Command finished", "Comando concluído", "Comando finalizado")
        let body = Self.exitText(code)
        inbox?.receiveEvent(InboxEvent(
            id: id.uuidString,
            kind: .command,
            title: title,
            context: body,
            admittedAt: instant,
            expiresAt: instant + .seconds(900),
            action: .viewCommand
        )) { [weak self] _ in
            guard self?.resultID == id else { return .unavailable }
            return .route(.command(ticketID: id))
        }
        if notificationAllowed == true {
            SystemNotifications.shared.post(Notice(id: "developer-command-completed", title: title, body: body))
        }
    }

    static func exitText(_ code: UInt8) -> String {
        code == 0 ? tr("Exited successfully", "Terminou com sucesso", "Terminó correctamente")
            : tr("Exit code \(code)", "Código de saída \(code)", "Código de salida \(code)")
    }

    private static func shellFunction(directory: URL) -> String {
        func quoted(_ value: String) -> String {
            "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }
        return """
        notch_done() (
          if [ "$#" -eq 0 ]; then return 2; fi
          if "$@"; then notch_status=0; else notch_status=$?; fi
          if cd -- \(quoted(directory.path)) 2>/dev/null && notch_tmp=$(/usr/bin/mktemp .status.XXXXXXXX 2>/dev/null); then
            if printf '%s\\n' "$notch_status" > "$notch_tmp"; then
              /bin/link "$notch_tmp" \(DeveloperCommandDirectory.statusName) 2>/dev/null || :
            fi
            /bin/rm -f "$notch_tmp"
          fi
          exit "$notch_status"
        )
        """
    }
}
