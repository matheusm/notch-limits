import Foundation
import Testing
@testable import NotchLimits

@Suite struct FileActionsDownloadTests {
    @Test func downloadsToChosenFileAndReportsProgressWithoutNetwork() async throws {
        let folder = TempDir()
        let destination = URL(fileURLWithPath: folder.path).appendingPathComponent("report.txt")
        let url = try #require(URL(string: "https://files.example.test/report.txt"))
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [DownloadFixtureProtocol.self]
        let progress = DownloadFixtureProgress()
        let result = try await FileActions.download(url, to: destination, configuration: config) { received, total in
            await progress.add(received, total)
        }
        #expect(result.currentFile() == destination)
        #expect(try Data(contentsOf: destination) == DownloadFixtureProtocol.payload)
        #expect(await progress.received == 65_536)
        #expect(await progress.total == Int64(DownloadFixtureProtocol.payload.count))
    }

    @Test func downloadIdentityRejectsAReplacementAndASymbolicLink() throws {
        let folder = TempDir()
        let destination = URL(fileURLWithPath: folder.write("report.txt", "First"))
        let identity = try #require(DownloadIdentity.read(at: destination))
        let result = DownloadCompletion(id: UUID(), destination: destination, identity: identity, completedAt: .now)
        let saved = destination.deletingLastPathComponent().appendingPathComponent("original")
        try FileManager.default.moveItem(at: destination, to: saved)
        try FileManager.default.createSymbolicLink(at: destination, withDestinationURL: saved)
        #expect(result.currentFile() == nil)
        try FileManager.default.removeItem(at: destination)
        try Data("Replacement".utf8).write(to: destination)
        #expect(result.currentFile() == nil)
    }

    @Test func cancellationBeforePublicationSkipsOutputButAfterCommitPreservesItsResult() throws {
        let canceled = DownloadPublication()
        canceled.cancel()
        #expect(throws: CancellationError.self) {
            try canceled.commit { throw FileActionError.invalidInput }
        }

        let root = TempDir()
        let destination = URL(fileURLWithPath: root.path).appendingPathComponent("done.txt")
        let output = try FileActionOutput(destination: destination)
        defer { output.removeStaging() }
        try Data("Done".utf8).write(to: output.staged)
        let publication = DownloadPublication()
        let fixtureID = UUID()
        let result = try publication.commit {
            let identity = DownloadIdentity.read(at: output.staged)
            try output.publish()
            publication.cancel()
            return DownloadCompletion(id: fixtureID, destination: destination, identity: identity, completedAt: .now)
        }
        #expect(result.id == fixtureID)
        #expect(result.currentFile() == destination)
        #expect(throws: CancellationError.self) { try publication.commit { result } }
    }

    @Test func publicationCollisionRemainsAnErrorWhenCanceledAfterEnteringCommit() throws {
        let root = TempDir()
        let destination = URL(fileURLWithPath: root.write("output.txt", "Original"))
        let output = try FileActionOutput(destination: destination)
        defer { output.removeStaging() }
        try Data("Replacement".utf8).write(to: output.staged)
        let publication = DownloadPublication()
        #expect(throws: DownloadPublicationError.self) {
            try publication.commit {
                publication.cancel()
                try output.publish()
                return DownloadCompletion(id: UUID(), destination: destination, identity: nil, completedAt: .now)
            }
        }
        #expect(try String(contentsOf: destination, encoding: .utf8) == "Original")
    }

    @MainActor @Test func openingPublishedFileUsesOriginalIdentityAndHandoffsOncePerClick() throws {
        let root = TempDir()
        let destination = URL(fileURLWithPath: root.write("private-file.txt", "Done"))
        let identity = try #require(DownloadIdentity.read(at: destination))
        let inbox = ProtectedTools()
        inbox.setInbox(true)
        let result = DownloadCompletion(id: UUID(), destination: destination, identity: identity, completedAt: .now)
        var effects: [String] = []
        result.publishNotice(to: inbox, enabled: { true }, reveal: { effects.append($0.path) })
        result.publishNotice(to: inbox, enabled: { true }, reveal: { effects.append($0.path) })
        let item = try #require(inbox.notificationSnapshot.items.first)
        #expect(inbox.notificationSnapshot.items.count == 1)
        #expect(!String(describing: item).contains(destination.lastPathComponent))
        #expect(inbox.performInboxAction(id: item.id, action: .revealDownload) { effects.append("handoff") } == .handedOff)
        #expect(effects == ["handoff", destination.path])
        try FileManager.default.removeItem(at: destination)
        #expect(inbox.performInboxAction(id: item.id, action: .revealDownload) { effects.append("unexpected") } == .unavailable)
        #expect(effects == ["handoff", destination.path])
    }

    @Test func HTTPFailureDoesNotPublishAnOutput() async throws {
        let folder = TempDir()
        let destination = URL(fileURLWithPath: folder.path).appendingPathComponent("missing.txt")
        let url = try #require(URL(string: "https://files.example.test/missing.txt"))
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [DownloadFixtureProtocol.self]
        await #expect(throws: (any Error).self) {
            try await FileActions.download(url, to: destination, configuration: config) { _, _ in }
        }
        #expect(!FileManager.default.fileExists(atPath: destination.path))
    }
}

private actor DownloadFixtureProgress {
    private(set) var received = 0
    private(set) var total: Int64 = 0

    func add(_ received: Int, _ total: Int64) {
        self.received = received
        self.total = total
    }
}

private final class DownloadFixtureProtocol: URLProtocol {
    static let payload = Data(repeating: 0x2d, count: 69_000)

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url,
              let response = HTTPURLResponse(
                  url: url,
                  statusCode: url.lastPathComponent == "report.txt" ? 200 : 404,
                  httpVersion: nil,
                  headerFields: ["Content-Length": "\(Self.payload.count)"]
              ) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.payload)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
