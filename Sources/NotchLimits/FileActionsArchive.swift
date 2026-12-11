import Foundation

extension FileActions {
    static func createZIP(_ sources: [URL], at destination: URL) throws {
        try publish(to: destination) { staging in
            let manager = FileManager.default
            let inputs = staging.deletingLastPathComponent().appendingPathComponent("inputs", isDirectory: true)
            try manager.createDirectory(at: inputs, withIntermediateDirectories: false)
            for source in sources {
                try checkRegularFile(source)
                try manager.copyItem(at: source, to: inputs.appendingPathComponent(source.lastPathComponent))
            }
            let arguments = ["-c", "--format", "zip", "-f", staging.path, "-C", inputs.path]
            try archiveCommand("/usr/bin/tar", arguments + sources.map { "./" + $0.lastPathComponent })
        }
    }

    static func extractZIP(_ source: URL, to destination: URL) throws {
        try checkRegularFile(source)
        let handle = try FileHandle(forReadingFrom: source)
        defer { try? handle.close() }
        let signature = try handle.read(upToCount: 4)
        guard signature == Data([0x50, 0x4b, 0x03, 0x04]) else { throw FileActionError.invalidInput }
        let quarantined = try source.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties != nil
        try publish(to: destination) { staging in
            let archive = staging.deletingLastPathComponent().appendingPathComponent(".input-\(UUID().uuidString).zip")
            try FileManager.default.copyItem(at: source, to: archive)
            try checkZIPSize(archive)
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            try archiveCommand("/usr/bin/tar", [
                "-xkf", archive.path, "-C", staging.path, "--no-same-owner", "--no-same-permissions",
                "--no-mac-metadata", "--no-xattrs", "--no-fflags", "--no-acls",
            ])
            try checkExtractedZIP(staging, quarantined: quarantined)
        }
    }

    private static func checkZIPSize(_ archive: URL) throws {
        let sink = archive.deletingPathExtension().appendingPathExtension("listing")
        try Data().write(to: sink)
        let handle = try FileHandle(forWritingTo: sink)
        defer { try? handle.close() }
        try archiveCommand("/usr/bin/unzip", ["-Z", "-t", archive.path], output: handle)
        let summary = try String(contentsOf: sink, encoding: .utf8)
        guard let match = summary.firstMatch(of: #/([0-9]+) files?, ([0-9]+) bytes uncompressed/#),
              let count = Int(match.1), (1...1000).contains(count),
              let bytes = Int(match.2), (0...250_000_000).contains(bytes)
        else { throw FileActionError.invalidInput }
    }

    private static func checkExtractedZIP(_ directory: URL, quarantined: Bool) throws {
        var failure: Error?
        guard let entries = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey],
            errorHandler: { _, error in failure = error; return false }
        ) else { throw FileActionError.output }
        var count = 0
        var total = 0
        if quarantined { try quarantine(directory) }
        for case let url as URL in entries {
            count += 1
            guard count <= 1000 else { throw FileActionError.invalidInput }
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey])
            guard values.isSymbolicLink == false else { throw FileActionError.invalidInput }
            if values.isDirectory != true {
                try checkRegularFile(url)
                let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
                guard (attributes[.referenceCount] as? Int) == 1,
                      let bytes = attributes[.size] as? Int, bytes <= 250_000_000 - total
                else { throw FileActionError.invalidInput }
                total += bytes
            }
            if quarantined { try quarantine(url) }
        }
        if let failure { throw failure }
    }

    private static func archiveCommand(_ executable: String, _ arguments: [String], output: FileHandle = .nullDevice) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = ["LANG": "C", "LC_ALL": "C"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw FileActionError.invalidInput }
    }
}
