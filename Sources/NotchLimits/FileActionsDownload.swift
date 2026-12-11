import AppKit
import CoreServices
import Foundation

extension FileActions {
    static func downloadURL(_ input: String) -> URL? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: text), components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty, components.user == nil, components.password == nil
        else { return nil }
        return components.url
    }

    static func downloadName(for url: URL) -> String {
        let raw = url.lastPathComponent
        let invalid = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/:"))
        let name = raw.components(separatedBy: invalid).joined(separator: "_")
        return name.isEmpty || name.hasPrefix(".") ? "Download" : name
    }

    @discardableResult
    static func download(
        _ url: URL,
        to destination: URL,
        configuration: URLSessionConfiguration = .ephemeral,
        progress: @escaping @Sendable (Int, Int64) async -> Void
    ) async throws -> DownloadCompletion {
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForResource = 1800
        let session = URLSession(configuration: configuration, delegate: FileActionsDownloadPolicy(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(from: url)
        let limit = 250_000_000
        guard let response = response as? HTTPURLResponse, (200...299).contains(response.statusCode),
              response.expectedContentLength <= limit else { throw FileActionError.invalidInput }

        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("notch-download-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: temporary) }
        let file = temporary.appendingPathComponent("download")
        try Data().write(to: file)
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        var buffer = Data()
        var total = 0
        var reported = Date.distantPast
        for try await byte in bytes {
            total += 1
            guard total <= limit else { throw FileActionError.invalidInput }
            buffer.append(byte)
            if buffer.count == 64 * 1024 {
                try Task.checkCancellation()
                try handle.write(contentsOf: buffer)
                buffer.removeAll(keepingCapacity: true)
                if Date().timeIntervalSince(reported) >= 0.25 {
                    await progress(total, response.expectedContentLength)
                    reported = Date()
                }
            }
        }
        try handle.write(contentsOf: buffer)
        try Task.checkCancellation()
        let output = try FileActionOutput(destination: destination)
        defer { output.removeStaging() }
        try FileManager.default.copyItem(at: file, to: output.staged)
        try quarantine(output.staged)
        let identity = DownloadIdentity.read(at: output.staged)
        let publication = DownloadPublication()
        return try await withTaskCancellationHandler {
            try publication.commit {
                try output.publish()
                return DownloadCompletion(id: UUID(), destination: destination, identity: identity, completedAt: .now)
            }
        } onCancel: {
            publication.cancel()
        }
    }

    static func quarantine(_ url: URL) throws {
        var file = url
        var values = URLResourceValues()
        values.quarantineProperties = [
            kLSQuarantineTypeKey as String: kLSQuarantineTypeWebDownload as String,
            kLSQuarantineAgentNameKey as String: "Notch Limits",
        ]
        try file.setResourceValues(values)
    }
}

struct DownloadIdentity: Equatable, Sendable {
    private let volume: String
    private let device: Int32
    private let inode: UInt64
    private let bornSeconds: Int
    private let bornNanoseconds: Int

    static func read(at file: URL) -> Self? {
        var value = stat()
        let freshURL = URL(fileURLWithPath: file.path)
        guard lstat(freshURL.path, &value) == 0, value.st_mode & S_IFMT == S_IFREG,
              value.st_ino != 0, value.st_birthtimespec.tv_sec > 0,
              let volume = try? freshURL.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString
        else { return nil }
        return Self(
            volume: volume,
            device: value.st_dev,
            inode: value.st_ino,
            bornSeconds: value.st_birthtimespec.tv_sec,
            bornNanoseconds: value.st_birthtimespec.tv_nsec
        )
    }
}

struct DownloadCompletion: Sendable {
    let id: UUID
    let destination: URL
    let identity: DownloadIdentity?
    let completedAt: ContinuousClock.Instant

    func currentFile() -> URL? {
        guard let identity, DownloadIdentity.read(at: destination) == identity else { return nil }
        return destination
    }

    @MainActor func publishNotice(
        to inbox: ProtectedTools,
        enabled: @escaping () -> Bool,
        reveal: @escaping (URL) -> Void = { NSWorkspace.shared.activateFileViewerSelecting([$0]) }
    ) {
        guard enabled() else { return }
        let event = InboxEvent(
            id: id.uuidString,
            kind: .download,
            title: tr("Download finished", "Download concluído", "Descarga finalizada"),
            context: tr("Saved to the selected folder", "Salvo na pasta escolhida", "Guardada en la carpeta elegida"),
            admittedAt: completedAt,
            expiresAt: completedAt + .seconds(900),
            action: identity == nil ? nil : .revealDownload
        )
        guard identity != nil else { inbox.receiveEvent(event); return }
        inbox.receiveEvent(event) { beforeHandoff in
            guard enabled(), currentFile() != nil, beforeHandoff(), enabled(), let file = currentFile() else { return .unavailable }
            reveal(file)
            return .handedOff
        }
    }
}

final class DownloadPublication: @unchecked Sendable {
    private let lock = NSLock()
    private var pending = true

    func cancel() {
        lock.withLock { pending = false }
    }

    func commit(_ publish: () throws -> DownloadCompletion) throws -> DownloadCompletion {
        let accepted = lock.withLock {
            guard pending, !Task.isCancelled else { return false }
            pending = false
            return true
        }
        guard accepted else { throw CancellationError() }
        do {
            return try publish()
        } catch {
            throw DownloadPublicationError(underlying: error)
        }
    }
}

struct DownloadPublicationError: LocalizedError {
    let underlying: Error

    var errorDescription: String? { underlying.localizedDescription }
}

final class FileActionsDownloadPolicy: NSObject, URLSessionTaskDelegate {
    static func permitsRedirect(from origin: URL, to destination: URL) -> Bool {
        FileActions.downloadURL(destination.absoluteString) != nil
            && origin.host?.lowercased() == destination.host?.lowercased()
            && (origin.port ?? 443) == (destination.port ?? 443)
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        guard let origin = task.originalRequest?.url, let destination = request.url,
              Self.permitsRedirect(from: origin, to: destination) else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}
