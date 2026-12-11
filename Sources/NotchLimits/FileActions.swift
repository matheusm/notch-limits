import Darwin
import Foundation

enum FileActionError: LocalizedError {
    case invalidInput, output, noResult, unavailable, noSavings

    var errorDescription: String? {
        switch self {
        case .invalidInput:
            return tr("Couldn’t use the selected input.", "Não foi possível usar a entrada.", "No se pudo usar la entrada.")
        case .output: return tr("The output couldn’t be created.", "Não foi possível criar o resultado.", "No se pudo crear el resultado.")
        case .noResult: return tr("Nothing was found.", "Nada foi encontrado.", "No se encontró nada.")
        case .noSavings:
            return tr(
                "This image is already as small as the export.",
                "Esta imagem já é tão pequena quanto a saída.",
                "Esta imagen ya es tan pequeña como la exportación."
            )
        case .unavailable: return tr("This action is unavailable.", "Esta ação está indisponível.", "Esta acción no está disponible.")
        }
    }
}

enum FileActions {
    static let preferenceKey = "showFileActions"
    static var title: String { tr("File actions", "Ações de arquivo", "Acciones de archivo") }

    private static let trackingKeys: Set<String> = [
        "utm_source", "utm_medium", "utm_campaign", "utm_term", "utm_content", "utm_id", "utm_source_platform",
        "utm_creative_format", "utm_marketing_tactic", "gclid", "dclid", "fbclid", "msclkid", "twclid", "ttclid",
        "igshid", "mc_cid", "mc_eid", "gbraid", "wbraid",
    ]

    static func cleanLink(_ input: String) -> String? {
        let link = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: link),
              ["http", "https"].contains(components.scheme?.lowercased() ?? ""),
              let host = components.host, !host.isEmpty else { return nil }
        let fragmentStart = link.firstIndex(of: "#") ?? link.endIndex
        guard let queryStart = link[..<fragmentStart].firstIndex(of: "?") else { return link }
        let query = link[link.index(after: queryStart)..<fragmentStart]
        let parts = query.split(separator: "&", omittingEmptySubsequences: false)
        let kept = parts.filter { part in
            let key = part.prefix { $0 != "=" }
            return !trackingKeys.contains(key.removingPercentEncoding?.lowercased() ?? "")
        }
        guard kept.count != parts.count else { return link }
        return link[..<queryStart] + (kept.isEmpty ? "" : "?" + kept.joined(separator: "&")) + link[fragmentStart...]
    }

    static func save(_ data: Data, to destination: URL) throws {
        try publish(to: destination) { staging in try data.write(to: staging) }
    }

    /// Renomeia no mesmo volume com exclusividade, inclusive quando outro processo cria o destino no intervalo.
    static func publish(to destination: URL, makeOutput: (URL) throws -> Void) throws {
        let output = try FileActionOutput(destination: destination)
        defer { output.removeStaging() }
        try makeOutput(output.staged)
        try output.publish()
    }

    static func checkRegularFile(_ url: URL) throws {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard url.isFileURL, values.isRegularFile == true, values.isSymbolicLink == false else { throw FileActionError.invalidInput }
    }
}

struct FileActionOutput {
    let staged: URL
    private let destination: URL
    private let temporary: URL

    init(destination: URL) throws {
        self.destination = destination
        let parent = destination.deletingLastPathComponent()
        temporary = parent.appendingPathComponent(".notch-limits-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        staged = temporary.appendingPathComponent(destination.lastPathComponent)
    }

    func publish() throws {
        guard renamex_np(staged.path, destination.path, UInt32(RENAME_EXCL)) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: destination.path])
        }
    }

    func removeStaging() { try? FileManager.default.removeItem(at: temporary) }
}
