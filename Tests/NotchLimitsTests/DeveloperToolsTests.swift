import Darwin
import Foundation
import Combine
import Testing
@testable import NotchLimits

@Suite("Local developer tools")
struct DeveloperToolsTests {
    @Test func countsOneClaudeResponseAndUsesTheLatestUsage() {
        let result = DeveloperTokenHistory.read(Data("""
        {"type":"assistant","message":{"id":"m1","model":"claude-sonnet-4-6","usage":{"input_tokens":100,"output_tokens":1}}}
        {"type":"assistant","message":{"id":"m1","model":"claude-sonnet-4-6",\
        "usage":{"input_tokens":100,"output_tokens":20,"cache_read_input_tokens":30}}}
        {"type":"assistant","message":{"id":"m2","model":"other","usage":{"input_tokens":20,"output_tokens":5}}}
        """.utf8), source: .claude)
        #expect(result.total == 175)
        #expect(result.pricedTokens == 150)
        #expect(abs(result.estimatedUSD - 0.000609) < 0.000000001)
    }

    @Test func codexUsesOnlyTheLatestValidCumulativeCounter() {
        let result = DeveloperTokenHistory.read(Data("""
        {"type":"event_msg","payload":{"type":"token_count","info":\
        {"total_token_usage":{"input_tokens":20,"output_tokens":5,"total_tokens":25}}}}
        {"type":"event_msg","payload":{"type":"token_count","info":\
        {"total_token_usage":{"input_tokens":50,"output_tokens":10,"total_tokens":65}}}}
        {"type":"event_msg","payload":{"type":"token_count","info":null}}
        """.utf8), source: .codex)
        #expect(result.total == 65)
        #expect(result.pricedTokens == 0)
    }

    @Test func geminiUsesRecordedTotalsWithoutAddingCachedOrThinkingTokens() {
        let result = DeveloperTokenHistory.read(Data("""
        {"sessionId":"s","projectHash":"p"}
        {"type":"gemini","id":"m1","tokens":{"input":20,"output":5,"cached":3,"thoughts":2,"total":27}}
        {"type":"gemini","id":"m1","tokens":{"input":20,"output":8,"cached":3,"thoughts":2,"total":30}}
        {"type":"gemini","id":"m2","tokens":{"total":10}}
        {"type":"user","id":"m3","tokens":{"total":99}}
        """.utf8), source: .gemini)
        #expect(result.total == 40)
    }

    @Test func geminiLegacySessionUsesMessageTotals() {
        let result = DeveloperTokenHistory.read(Data("""
        {"sessionId":"s","projectHash":"p","messages":[{"type":"gemini","id":"m1","tokens":{"total":27}}]}
        """.utf8), source: .gemini)
        #expect(result.total == 27)
    }

    @Test func historyReadsOnlyTheSelectedArtifactTypesAndIgnoresSymlinks() throws {
        let directory = TempDir()
        let line = #"{"type":"gemini","id":"m1","tokens":{"total":27}}"#
        let kept = directory.write("p/chats/session-a.jsonl", line)
        directory.write("p/other/session-b.jsonl", line)
        let root = URL(fileURLWithPath: directory.path)
        try FileManager.default.createSymbolicLink(atPath: directory.path + "/p/chats/session-link.jsonl", withDestinationPath: kept)
        let totals = DeveloperTokenHistory.scan(accounts: [], geminiRoot: root)
        #expect(totals[.gemini]?.total == 27)
    }

    @Test func parsesUniqueListeningAddressesAndProcesses() {
        let rows = DeveloperInspection.listeners("""
        p420
        cnode
        n127.0.0.1:3000
        n127.0.0.1:3000
        p44
        cpostgres
        n[::1]:5432
        """)
        #expect(rows.map(\.endpoint) == ["127.0.0.1:3000", "[::1]:5432"])
        #expect(rows.map(\.pid) == [420, 44])
    }

    @Test func terminalRowsExcludeBackgroundProcessesAndKeepOnlyProcessNames() {
        let rows = DeveloperInspection.terminalProcesses("""
        ?? S 50 background
        ttys001 S 55 zsh
        ttys001 S+ 56 zsh
        ttys001 R+ 57 swift-build
        s002 S+ 58 Terminal Helper
        """)
        #expect(rows.map(\.device) == ["s002", "ttys001", "ttys001"])
        #expect(rows.map(\.pid) == [58, 56, 57])
        #expect(rows.map(\.process) == ["Terminal Helper", "zsh", "swift-build"])
    }

    @Test func findsAListenerOwnedByTheTestProcess() throws {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        try #require(descriptor >= 0)
        defer { close(descriptor) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        try withUnsafeMutablePointer(to: &address) { pointer in
            try pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                try #require(bind(descriptor, $0, size) == 0)
                try #require(listen(descriptor, 1) == 0)
                try #require(getsockname(descriptor, $0, &size) == 0)
            }
        }
        let pid = getpid()
        let endpoint = "127.0.0.1:\(UInt16(bigEndian: address.sin_port))"
        let rows = try DeveloperInspection.listeningTCP(processID: pid)
        #expect(rows.contains { $0.pid == Int(pid) && $0.endpoint == endpoint })
    }

    @Test func homebrewListsOnlyInstalledDirectoriesInKnownSubfolders() {
        let directory = TempDir()
        directory.write("Cellar/jq/1.8/receipt", "")
        directory.write("Caskroom/ghostty/1.2/receipt", "")
        directory.write("Cellar/unrelated.txt", "")
        #expect(DeveloperInspection.packages(prefixes: [URL(fileURLWithPath: directory.path)]).map(\.name) == ["jq", "ghostty"])
    }

    @MainActor
    @Test(arguments: ["/bin/zsh", "/bin/bash"])
    func shellWrapperReportsExitWithoutChangingIt(shellPath: String) async throws {
        let home = TempDir()
        let tools = DeveloperTools(watchRoot: URL(fileURLWithPath: home.path))
        let (completion, observation) = AsyncStream<DeveloperTools.Completion>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let subscription = tools.$completion.sink { state in
            if case .finished = state { observation.yield(state); observation.finish() }
        }
        defer { subscription.cancel() }
        let script = try #require(tools.startWatching())
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: shellPath)
        shell.arguments = ["-c", script + "\nnotch_done /usr/bin/false"]
        shell.environment = ["LC_ALL": "C", "ZDOTDIR": home.path]
        try shell.run()
        shell.waitUntilExit()
        #expect(shell.terminationStatus == 1)
        let timeout = Task {
            try? await Task.sleep(for: .seconds(2))
            observation.finish()
        }
        defer { timeout.cancel() }
        var states = completion.makeAsyncIterator()
        #expect(await states.next() == .finished(1))
        #expect(tools.completion == .finished(1))
        #expect(try FileManager.default.contentsOfDirectory(atPath: home.path).isEmpty)
    }

    @MainActor @Test func oldCommandCallbacksAndExactDeadlineCannotCompleteANewTicket() throws {
        let root = TempDir()
        let start = ContinuousClock.now
        var now = start
        var changes: [@MainActor () -> Void] = []
        var exitCode: UInt8?
        var canceled = 0
        let inbox = ProtectedTools(now: { now })
        inbox.setInbox(true)
        let tools = DeveloperTools(
            watchRoot: URL(fileURLWithPath: root.path),
            subscribe: { _, changed in
                changes.append(changed)
                return DeveloperCommandWatch(read: { exitCode }, cancel: { canceled += 1 })
            },
            now: { now },
            schedule: { _, _ in {} }
        )
        tools.useInbox(inbox)
        try #require(tools.startWatching() != nil)
        tools.stopWatching()
        try #require(tools.startWatching() != nil)
        exitCode = 255
        changes[0]()
        #expect(tools.completion == .waiting)
        now = start + .seconds(8 * 3_600)
        changes[1]()
        #expect(tools.completion == .expired)
        #expect(canceled == 2)
        #expect(inbox.notificationSnapshot.items.isEmpty)
    }

    @MainActor @Test func firstCommandCompletionPublishesOnceAndCanBeOpenedUntilReplacement() throws {
        let root = TempDir()
        var changed: (@MainActor () -> Void)?
        var exitCode: UInt8?
        let inbox = ProtectedTools()
        inbox.setInbox(true)
        let tools = DeveloperTools(watchRoot: URL(fileURLWithPath: root.path), subscribe: { _, callback in
            changed = callback
            return DeveloperCommandWatch(read: { exitCode }, cancel: {})
        })
        tools.useInbox(inbox)
        try #require(tools.startWatching() != nil)
        exitCode = 255
        changed?()
        exitCode = 0
        changed?()
        #expect(tools.completion == .finished(255))
        let item = try #require(inbox.notificationSnapshot.items.first)
        let ticketID = try #require(UUID(uuidString: item.id))
        #expect(inbox.performInboxAction(id: item.id, action: .viewCommand, beforeHandoff: {}) == .route(.command(ticketID: ticketID)))
        #expect(tools.showCommandResult(ticketID: ticketID))
        exitCode = nil
        try #require(tools.startWatching() != nil)
        defer { tools.stopWatching() }
        #expect(inbox.notificationSnapshot.items.isEmpty)
        #expect(!tools.showCommandResult(ticketID: ticketID))
    }

    @MainActor @Test func commandStatusRejectsMalformedAndSpecialFiles() throws {
        let dir = TempDir()
        let descriptor = open(dir.path, O_RDONLY | O_DIRECTORY)
        try #require(descriptor >= 0)
        defer { close(descriptor) }
        let status = dir.path + "/status"
        for invalid in ["-1\n", "+1\n", "256\n", "1", "1\n\n", "0000\n", "1 2\n"] {
            try Data(invalid.utf8).write(to: URL(fileURLWithPath: status))
            #expect(DeveloperCommandWatch.exitCode(in: descriptor) == nil)
        }
        try FileManager.default.removeItem(atPath: status)
        let other = dir.write("other", "0\n")
        try FileManager.default.createSymbolicLink(atPath: status, withDestinationPath: other)
        #expect(DeveloperCommandWatch.exitCode(in: descriptor) == nil)
        try FileManager.default.removeItem(atPath: status)
        try #require(mkfifo(status, 0o600) == 0)
        #expect(DeveloperCommandWatch.exitCode(in: descriptor) == nil)
    }
}

extension DeveloperToolsTests {
    @MainActor @Test func shellWrapperLeavesNoTicketWhenObserverSeesTheTemporaryLink() async throws {
        let root = TempDir()
        let tools = DeveloperTools(watchRoot: URL(fileURLWithPath: root.path))
        let (completion, observation) = AsyncStream<DeveloperTools.Completion>.makeStream()
        let subscription = tools.$completion.sink { state in
            if case .finished = state { observation.yield(state); observation.finish() }
        }
        defer { subscription.cancel() }
        let script = try #require(tools.startWatching())
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/bash")
        // Pausa o wrapper real entre a publicação e a remoção do link temporário.
        let pauseAfterPublishing = #"""
        set -T
        trap 'case "$BASH_COMMAND" in /bin/rm\ *) printf "paused\n"; read -r _ || :; trap - DEBUG;; esac' DEBUG
        notch_done /usr/bin/true
        """#
        shell.arguments = ["-c", script + "\n" + pauseAfterPublishing]
        let input = Pipe()
        let output = Pipe()
        shell.standardInput = input
        shell.standardOutput = output
        let (paused, signal) = AsyncStream<Bool>.makeStream()
        output.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if !data.isEmpty { signal.yield(true) }
            signal.finish()
        }
        defer { output.fileHandleForReading.readabilityHandler = nil }
        try shell.run()
        let timeout = Task {
            try? await Task.sleep(for: .seconds(2))
            signal.finish()
            observation.finish()
        }
        defer { timeout.cancel() }
        var gates = paused.makeAsyncIterator()
        #expect(await gates.next() == true)
        tools.reconcileCommand()
        #expect(tools.completion == .waiting)
        try input.fileHandleForWriting.close()
        var states = completion.makeAsyncIterator()
        #expect(await states.next() == .finished(0))
        shell.waitUntilExit()
        #expect(shell.terminationStatus == 0)
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
    }

    @MainActor @Test func losingTicketIdentityPreservesTheReplacementAfterRepeatedCleanup() throws {
        let root = TempDir()
        let folder = URL(fileURLWithPath: root.path)
        var cancellations = 0
        let tools = DeveloperTools(watchRoot: folder, subscribe: { directory, changed in
            let watch = DeveloperCommandWatch.subscribe(directory, changed: changed)
            let cancel = {
                cancellations += 1
                watch.cancel()
            }
            return DeveloperCommandWatch(read: watch.read, cancel: cancel)
        })
        try #require(tools.startWatching() != nil)
        let ticket = try #require(FileManager.default.contentsOfDirectory(atPath: root.path).first)
        let path = folder.appendingPathComponent(ticket)
        let original = folder.appendingPathComponent("original")
        try FileManager.default.moveItem(at: path, to: original)
        let status = root.write(ticket + "/status", "replacement")

        tools.reconcileCommand()
        #expect(tools.completion == .unavailable)
        #expect(FileManager.default.fileExists(atPath: status))
        tools.stopWatching()
        tools.stopWatching()
        #expect(cancellations == 1)
        #expect(try String(contentsOfFile: status, encoding: .utf8) == "replacement")
    }

    @MainActor @Test func failedSubscriptionPreservesTheReplacementAtTheTicketPath() throws {
        let root = TempDir()
        let folder = URL(fileURLWithPath: root.path)
        var status: String?
        let tools = DeveloperTools(watchRoot: folder, subscribe: { directory, _ in
            do {
                try FileManager.default.moveItem(at: directory.url, to: folder.appendingPathComponent("original"))
                status = root.write(directory.url.lastPathComponent + "/status", "replacement")
            } catch {
                Issue.record("Could not replace the fixture directory")
            }
            return nil
        })

        #expect(tools.startWatching() == nil)
        #expect(tools.completion == .unavailable)
        let replacement = try #require(status)
        #expect(try String(contentsOfFile: replacement, encoding: .utf8) == "replacement")
    }

    @MainActor
    @Test func cancelRemovesTheTicketAndLeavesTheShellInControl() throws {
        let home = TempDir()
        let tools = DeveloperTools(watchRoot: URL(fileURLWithPath: home.path))
        let script = try #require(tools.startWatching())
        tools.reset()
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/zsh")
        shell.arguments = ["-f", "-c", script + "\nnotch_done /usr/bin/true"]
        try shell.run()
        shell.waitUntilExit()
        #expect(shell.terminationStatus == 0)
        #expect(tools.completion == .idle)
        #expect(try FileManager.default.contentsOfDirectory(atPath: home.path).isEmpty)
    }
}
