import CoreFoundation
import Foundation

enum DeveloperTokenSource: String, CaseIterable {
    case claude = "Claude Code"
    case codex = "Codex"
    case gemini = "Gemini CLI"
}

struct DeveloperTokenTotal {
    var total = 0
    var pricedTokens = 0
    var estimatedUSD = 0.0

    mutating func add(_ other: Self) {
        total += other.total
        pricedTokens += other.pricedTokens
        estimatedUSD += other.estimatedUSD
    }
}

enum DeveloperTokenHistory {
    private static let artifactLimit = 4 * 1_024 * 1_024
    private static let scannedEntries = 4_096
    private static let sampledFiles = 12
    private static let fileKeys: Set<URLResourceKey> = [.isRegularFileKey, .contentModificationDateKey]

    static func scan(
        accounts: [Account],
        geminiRoot: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".gemini/tmp")
    ) -> [DeveloperTokenSource: DeveloperTokenTotal] {
        var roots: [DeveloperTokenSource: [URL]] = [.gemini: [geminiRoot]]
        for account in accounts where account.enabled {
            let root = URL(fileURLWithPath: account.provider.path, isDirectory: true)
            switch account.provider {
            case .claude: roots[.claude, default: []].append(root.appendingPathComponent("projects"))
            case .codex: roots[.codex, default: []].append(root.appendingPathComponent("sessions"))
            }
        }
        return roots.reduce(into: [:]) { sums, entry in
            let source = entry.key
            let artifacts = files(in: entry.value, source: source).lazy.compactMap { developerReadFile($0, maxBytes: artifactLimit) }
            if source == .claude {
                sums[source] = claude(artifacts.lazy.flatMap { records($0) })
            } else {
                sums[source] = artifacts.reduce(into: DeveloperTokenTotal()) { $0.add(read($1, source: source)) }
            }
        }
    }

    private static func files(in folders: [URL], source: DeveloperTokenSource) -> [URL] {
        var candidates: [URL: Date] = [:]
        var remaining = scannedEntries
        for folder in Set(folders.map { $0.resolvingSymlinksInPath() }).sorted(by: { $0.path < $1.path }) {
            guard remaining > 0,
                  let entries = FileManager.default.enumerator(
                      at: folder, includingPropertiesForKeys: Array(fileKeys), options: .skipsHiddenFiles
                  ) else { continue }
            for case let url as URL in entries.prefix(remaining) {
                remaining -= 1
                guard matches(url, source: source),
                      let values = try? url.resourceValues(forKeys: fileKeys), values.isRegularFile == true
                else { continue }
                candidates[url] = values.contentModificationDate ?? .distantPast
            }
        }
        let sorted = candidates.keys.sorted {
            let first = candidates[$0] ?? .distantPast, second = candidates[$1] ?? .distantPast
            return first == second ? $0.path < $1.path : first > second
        }
        return Array(sorted.prefix(sampledFiles))
    }

    private static func matches(_ url: URL, source: DeveloperTokenSource) -> Bool {
        if source == .gemini {
            return url.deletingLastPathComponent().lastPathComponent == "chats"
                && url.lastPathComponent.hasPrefix("session-")
                && ["json", "jsonl"].contains(url.pathExtension)
        }
        return url.pathExtension == "jsonl"
    }

    static func read(_ data: Data, source: DeveloperTokenSource) -> DeveloperTokenTotal {
        if source == .gemini, let session = json(data), let messages = session["messages"] as? [[String: Any]] {
            return gemini(messages)
        }
        let lines = records(data)
        switch source {
        case .claude:
            return claude(lines)
        case .codex:
            return DeveloperTokenTotal(total: lines.compactMap(codex).last ?? 0)
        case .gemini:
            return gemini(lines)
        }
    }

    private static func records(_ data: Data) -> some Sequence<[String: Any]> {
        data.split(separator: 10).lazy.compactMap { json(Data($0)) }
    }

    private static func json(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private static func claude(_ records: some Sequence<[String: Any]>) -> DeveloperTokenTotal {
        var responses: [String: DeveloperTokenTotal] = [:]
        for record in records {
            guard record["type"] as? String == "assistant", let message = record["message"] as? [String: Any],
                  let id = message["id"] as? String, !id.isEmpty,
                  let usage = message["usage"] as? [String: Any],
                  let input = count(usage["input_tokens"]), let output = count(usage["output_tokens"])
            else { continue }
            let cached = count(usage["cache_read_input_tokens"]) ?? 0
            let written = count(usage["cache_creation_input_tokens"]) ?? 0
            let total = input + output + cached + written
            let usd = sonnetCost(model: message["model"] as? String, usage: usage, input: input, output: output, cached: cached)
            let result = DeveloperTokenTotal(total: total, pricedTokens: usd == nil ? 0 : total, estimatedUSD: usd ?? 0)
            if total >= (responses[id]?.total ?? 0) { responses[id] = result }
        }
        return responses.values.reduce(into: DeveloperTokenTotal()) { $0.add($1) }
    }

    private static func sonnetCost(
        model: String?, usage: [String: Any], input: Int, output: Int, cached: Int
    ) -> Double? {
        let details = usage["cache_creation"] as? [String: Any]
        let short = count(details?["ephemeral_5m_input_tokens"]) ?? 0
        let long = count(details?["ephemeral_1h_input_tokens"]) ?? 0
        guard short + long == (count(usage["cache_creation_input_tokens"]) ?? 0) else { return nil }
        // shortcut: tabela de dois modelos; ampliar se outros preços estáveis forem necessários.
        switch model {
        case "claude-sonnet-4-6":
            return (3 * Double(input) + 15 * Double(output) + 0.30 * Double(cached)
                    + 3.75 * Double(short) + 6 * Double(long)) / 1_000_000
        case "claude-sonnet-5-5":
            return (2 * Double(input) + 10 * Double(output) + 0.10 * Double(cached)
                    + 2.50 * Double(short) + 4 * Double(long)) / 1_000_000
        default: return nil
        }
    }

    private static func codex(_ record: [String: Any]) -> Int? {
        guard record["type"] as? String == "event_msg",
              let event = record["payload"] as? [String: Any], event["type"] as? String == "token_count",
              let info = event["info"] as? [String: Any], let usage = info["total_token_usage"] as? [String: Any],
              let input = count(usage["input_tokens"]), let output = count(usage["output_tokens"]),
              input + output > 0
        else { return nil }
        return count(usage["total_tokens"])
    }

    private static func gemini(_ records: some Sequence<[String: Any]>) -> DeveloperTokenTotal {
        var messages: [String: Int] = [:]
        for record in records {
            let checkpoint = record["$set"] as? [String: Any]
            for message in checkpoint?["messages"] as? [[String: Any]] ?? [record] {
                guard message["type"] as? String == "gemini", let id = message["id"] as? String, !id.isEmpty,
                      let usage = message["tokens"] as? [String: Any], let total = count(usage["total"])
                else { continue }
                messages[id] = total
            }
        }
        return DeveloperTokenTotal(total: messages.values.reduce(0, +))
    }

    private static func count(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              let count = number as? Int, (0...1_000_000_000_000).contains(count)
        else { return nil }
        return count
    }
}
