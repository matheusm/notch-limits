import Darwin
import Foundation

// Não segue symlinks ou bloqueia se um artefato for substituído por um pipe.
func developerReadFile(_ url: URL, maxBytes: Int) -> Data? {
    let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
    guard descriptor >= 0 else { return nil }
    let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    defer { try? handle.close() }
    var info = stat()
    guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size <= maxBytes,
          let data = try? handle.read(upToCount: maxBytes + 1), data.count <= maxBytes
    else { return nil }
    return data
}

enum DeveloperInspection {
    struct Listener: Hashable {
        let endpoint: String
        let pid: Int
        let process: String
    }

    struct Package: Hashable {
        let name: String
        let isCask: Bool
        let prefix: String
    }

    struct TerminalProcess: Hashable {
        let device: String
        let pid: Int
        let process: String
    }

    enum Failure: Error {
        case unavailable
    }

    static let brewPrefixes = ["/opt/homebrew", "/usr/local"].map { URL(fileURLWithPath: $0, isDirectory: true) }

    static func packages(prefixes: [URL] = brewPrefixes) -> [Package] {
        prefixes.flatMap { folder in
            ["Cellar", "Caskroom"].flatMap { kind in
                let directory = folder.appendingPathComponent(kind)
                let entries = FileManager.default.enumerator(
                    at: directory,
                    includingPropertiesForKeys: [.isDirectoryKey],
                    options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]
                )
                return (entries?.prefix(512).compactMap { item -> Package? in
                    guard let url = item as? URL, (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
                    else { return nil }
                    return Package(name: url.lastPathComponent, isCask: kind == "Caskroom", prefix: folder.path)
                } ?? []).sorted { $0.name < $1.name }
            }
        }
    }

    static func listeners(_ output: String) -> [Listener] {
        var pid: Int?
        var process = ""
        var rows: [Listener] = []
        var known: Set<Listener> = []
        for line in output.split(separator: "\n") {
            let value = String(line.dropFirst())
            switch line.first {
            case "p":
                pid = Int(value)
                process = ""
            case "c":
                process = value
            case "n":
                guard let pid, pid > 0, !process.isEmpty, !value.isEmpty else { continue }
                let row = Listener(endpoint: value, pid: pid, process: process)
                if known.insert(row).inserted { rows.append(row) }
            default: break
            }
        }
        return rows.sorted { ($0.endpoint, $0.pid, $0.process) < ($1.endpoint, $1.pid, $1.process) }
    }

    static func listeningTCP(processID: Int32? = nil) throws -> [Listener] {
        let selection = processID.map { ["-a", "-p", String($0)] } ?? []
        let arguments = ["-nP", "-b", "-iTCP", "-sTCP:LISTEN", "-Fpcn"] + selection
        return try listeners(capture("/usr/sbin/lsof", arguments: arguments, allowed: [0, 1]))
    }

    static func terminalProcesses() throws -> [TerminalProcess] {
        let arguments = ["-U", String(getuid()), "-o", "tty=,state=,pid=,ucomm="]
        return try terminalProcesses(capture("/bin/ps", arguments: arguments, allowed: [0, 1]))
    }

    static func terminalProcesses(_ output: String) -> [TerminalProcess] {
        output.split(separator: "\n").compactMap { line -> TerminalProcess? in
            let fields = line.split(maxSplits: 3, whereSeparator: \.isWhitespace)
            guard fields.count == 4, fields[0] != "??", !fields[0].hasSuffix("-"), fields[1].contains("+"),
                  let pid = Int(fields[2]), pid > 0
            else { return nil }
            return TerminalProcess(device: String(fields[0]), pid: pid, process: String(fields[3]))
        }.sorted { ($0.device, $0.pid) < ($1.device, $1.pid) }
    }

    private static func capture(_ executable: String, arguments: [String], allowed: [Int32]) throws -> String {
        let process = Process()
        let pipe = Pipe()
        let reader = pipe.fileHandleForReading
        defer { try? reader.close() }
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = ["LC_ALL": "C"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        let descriptor = reader.fileDescriptor
        guard fcntl(descriptor, F_SETFL, O_NONBLOCK) != -1 else { throw Failure.unavailable }
        try process.run()
        defer {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            process.waitUntilExit()
        }
        let deadline = ContinuousClock.now + .seconds(3)
        let output = try readPipe(descriptor, until: deadline)
        while process.isRunning && ContinuousClock.now < deadline { Thread.sleep(forTimeInterval: 0.025) }
        guard !process.isRunning, process.terminationReason == .exit, allowed.contains(process.terminationStatus),
              let text = String(bytes: output, encoding: .utf8) else {
            throw Failure.unavailable
        }
        return text
    }

    private static func readPipe(_ descriptor: Int32, until deadline: ContinuousClock.Instant) throws -> Data {
        var buffer = [UInt8](repeating: 0, count: 8_192)
        var result = Data()
        while ContinuousClock.now < deadline {
            let bytes = Darwin.read(descriptor, &buffer, buffer.count)
            if bytes == 0 { return result }
            if bytes > 0 {
                guard result.count + bytes <= 256 * 1_024 else { throw Failure.unavailable }
                result.append(buffer, count: bytes)
            } else if errno == EAGAIN || errno == EINTR {
                Thread.sleep(forTimeInterval: 0.025)
            } else {
                throw Failure.unavailable
            }
        }
        throw Failure.unavailable
    }
}
