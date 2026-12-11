import Foundation

struct DeveloperCommandDirectory {
    static let statusName = "status"
    let url: URL
    private let handle: FileHandle

    init?(_ url: URL) {
        let descriptor = open(url.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else { return nil }
        self.url = url
        handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }

    var descriptor: Int32 { handle.fileDescriptor }

    var isCurrent: Bool {
        var original = stat()
        var current = stat()
        return fstat(descriptor, &original) == 0 && lstat(url.path, &current) == 0
            && original.st_dev == current.st_dev && original.st_ino == current.st_ino
    }

    func removeOwnedFiles() {
        guard isCurrent else { return }
        _ = unlinkat(descriptor, Self.statusName, 0)
        // O último passo só pode remover um diretório vazio, mesmo se o caminho mudar.
        if isCurrent { _ = rmdir(url.path) }
    }

    func close() { try? handle.close() }
}

struct DeveloperCommandWatch {
    let read: () -> UInt8?
    let cancel: () -> Void

    @MainActor static func subscribe(_ directory: DeveloperCommandDirectory, changed: @escaping @MainActor () -> Void) -> Self {
        let descriptor = directory.descriptor
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .rename, .delete, .revoke], queue: .main
        )
        source.setRegistrationHandler { MainActor.assumeIsolated { changed() } }
        source.setEventHandler { MainActor.assumeIsolated { changed() } }
        source.setCancelHandler { directory.close() }
        source.resume()
        return Self(read: { exitCode(in: descriptor) }, cancel: { source.cancel() })
    }

    static func exitCode(in directory: Int32) -> UInt8? {
        let descriptor = openat(directory, DeveloperCommandDirectory.statusName, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }
        var attributes = stat()
        // O link temporário some antes de liberar o diretório com rmdir.
        guard fstat(descriptor, &attributes) == 0, attributes.st_mode & S_IFMT == S_IFREG,
              attributes.st_nlink == 1, (2...4).contains(attributes.st_size) else { return nil }
        var bytes = [UInt8](repeating: 0, count: 5)
        let count = bytes.withUnsafeMutableBytes { Darwin.read(descriptor, $0.baseAddress, $0.count) }
        guard (2...4).contains(count), bytes[count - 1] == 10 else { return nil }
        let digits = bytes.prefix(count - 1)
        guard digits.allSatisfy({ (48...57).contains($0) }),
              let status = String(bytes: digits, encoding: .utf8) else { return nil }
        return UInt8(status)
    }
}
