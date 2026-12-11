import AppKit
import AVFoundation
import Foundation

enum SystemReleaseCheck {
    enum Result: Equatable {
        case available(String)
        case current(String)
        case unknownInstalled(String)
    }

    enum Failure: Error { case invalidResponse }

    private struct Release: Decodable {
        let tagName: String
    }

    static var installed: String? { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String }

    static func fetch(
        installed: String?,
        load: (URLRequest) async throws -> (Data, URLResponse)
    ) async throws -> Result {
        guard let url = URL(string: "https://api.github.com/repos/matheusm/notch-limits/releases/latest") else {
            throw Failure.invalidResponse
        }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await load(request)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              response.url?.scheme == "https", response.url?.host == "api.github.com",
              let release = try? decoder.decode(Release.self, from: data) else { throw Failure.invalidResponse }
        return try result(installed: installed, latest: release.tagName)
    }

    static func fetch() async throws -> Result {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        return try await fetch(installed: installed) { try await session.data(for: $0) }
    }

    static func result(installed: String?, latest: String) throws -> Result {
        guard let published = version(latest) else { throw Failure.invalidResponse }
        guard let installed = installed.flatMap(version) else { return .unknownInstalled(latest) }
        return installed.lexicographicallyPrecedes(published) ? .available(latest) : .current(latest)
    }

    private static func version(_ tag: String) -> [Int]? {
        let value = tag.hasPrefix("v") ? tag.dropFirst() : tag[...]
        let components = value.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(components.count),
              components.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } })
        else { return nil }
        let numbers = components.compactMap { Int($0) }
        guard numbers.count == components.count else { return nil }
        return numbers + Array(repeating: 0, count: 3 - numbers.count)
    }
}

struct SystemFileMode {
    let name: String
    let permissions: String

    init(url: URL) throws {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard let mode = attributes[.posixPermissions] as? NSNumber else { throw CocoaError(.fileReadUnknown) }
        name = url.lastPathComponent
        permissions = String(format: "%04o", mode.uint32Value)
    }
}

struct SystemAppRemoval: Equatable {
    let url: URL
    private let device: UInt64
    private let inode: UInt64

    static func candidate(_ url: URL, in roots: [URL], own: URL?, running: [URL]) -> Self? {
        guard url.isFileURL, url.pathExtension.lowercased() == "app" else { return nil }
        let freshURL = URL(fileURLWithPath: url.path)
        let values = try? freshURL.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values?.isDirectory == true, values?.isSymbolicLink == false else { return nil }
        let resolved = url.resolvingSymlinksInPath()
        let parent = resolved.deletingLastPathComponent().path
        guard roots.contains(where: { $0.resolvingSymlinksInPath().path == parent }),
              own?.resolvingSymlinksInPath().path != resolved.path,
              !running.contains(where: { $0.resolvingSymlinksInPath().path == resolved.path }),
              let bundle = Bundle(url: url), let identifier = bundle.bundleIdentifier,
              identifier != "com.apple", !identifier.hasPrefix("com.apple."),
              bundle.object(forInfoDictionaryKey: "CFBundlePackageType") as? String == "APPL" else { return nil }
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let device = attributes[.systemNumber] as? NSNumber,
              let inode = attributes[.systemFileNumber] as? NSNumber else { return nil }
        return Self(url: url, device: device.uint64Value, inode: inode.uint64Value)
    }

    @MainActor static func candidate(_ url: URL) -> Self? {
        let manager = FileManager.default
        let roots = [.localDomainMask, .userDomainMask].flatMap { manager.urls(for: .applicationDirectory, in: $0) }
        let running = NSWorkspace.shared.runningApplications.compactMap(\.bundleURL)
        return candidate(url, in: roots, own: Bundle.main.bundleURL, running: running)
    }
}

struct SystemDisplayReading: Identifiable {
    let id: CGDirectDisplayID
    let name: String
    let internalDisplay: Bool
    let refreshRate: Double?
    let maximum: Int?

    @MainActor static func read() -> [Self] {
        NSScreen.screens.compactMap { display in
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            guard let id = (display.deviceDescription[key] as? NSNumber)?.uint32Value else { return nil }
            let refreshRate = CGDisplayCopyDisplayMode(id)?.refreshRate
            return Self(
                id: id,
                name: display.localizedName,
                internalDisplay: CGDisplayIsBuiltin(id) != 0,
                refreshRate: refreshRate.flatMap { $0 > 0 ? $0 : nil },
                maximum: display.maximumFramesPerSecond > 0 ? display.maximumFramesPerSecond : nil
            )
        }
    }
}

struct SystemPermissionReadings {
    let camera: AVAuthorizationStatus
    let microphone: AVAuthorizationStatus
    let screenCapture: Bool
    let accessibility: Bool

    static func read() -> Self {
        Self(
            camera: AVCaptureDevice.authorizationStatus(for: .video),
            microphone: AVCaptureDevice.authorizationStatus(for: .audio),
            screenCapture: CGPreflightScreenCaptureAccess(),
            accessibility: AXIsProcessTrusted()
        )
    }
}
