import CryptoKit
import Foundation

let restoreQuotasKey = "restoreQuotas"

struct QuotaCache {
    static let directory = URL(fileURLWithPath: "\(home)/Library/Caches/dev.martins.notchlimits", isDirectory: true)
    private static let maxBytes = 512 * 1024
    private static let maxAccounts = 64

    private let file: URL
    private var readings: [String: SavedQuota] = [:]

    init(directory: URL) {
        file = directory.appendingPathComponent("quota-readings.json")
    }

    mutating func hydrate(accounts: [Account], now: Date) -> [String: Usage] {
        guard let decoded = read() else { return [:] }
        var restored: [String: Usage] = [:]
        for account in accounts {
            let key = Self.key(for: account.id)
            guard let record = decoded[key], record.isValid(at: now) else { continue }
            readings[key] = record
            if account.enabled {
                restored[account.id] = Usage(windows: record.windows, updatedAt: record.updatedAt, isRestored: true)
            }
        }
        return restored
    }

    mutating func save(_ usage: [String: Usage], now: Date) {
        var updated = readings
        for (id, live) in usage {
            guard !live.isRestored, let record = live.validatedQuota(at: now) else { continue }
            let key = Self.key(for: id)
            guard updated[key].map({ $0.updatedAt <= record.updatedAt }) ?? true else { continue }
            updated[key] = record
        }
        if updated.count > Self.maxAccounts {
            let order = updated.sorted { ($0.value.updatedAt, $0.key) > ($1.value.updatedAt, $1.key) }
            let retained = Set(order.prefix(Self.maxAccounts).map(\.key))
            updated = updated.filter { retained.contains($0.key) }
        }
        guard updated != readings, write(updated) else { return }
        readings = updated
    }

    mutating func clear() {
        readings = [:]
        let manager = FileManager.default
        let type = (try? manager.attributesOfItem(atPath: file.path))?[.type] as? FileAttributeType
        guard type == .typeRegular || type == .typeSymbolicLink else { return }
        try? manager.removeItem(at: file)
    }

    private func read() -> [String: SavedQuota]? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
        guard attributes?[.type] as? FileAttributeType == .typeRegular,
              let handle = FileHandle(forReadingAtPath: file.path)
        else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: Self.maxBytes + 1), data.count <= Self.maxBytes,
              let decoded = try? JSONDecoder().decode([String: SavedQuota].self, from: data), decoded.count <= Self.maxAccounts
        else { return nil }
        return decoded
    }

    private func write(_ updated: [String: SavedQuota]) -> Bool {
        guard let data = try? JSONEncoder().encode(updated), data.count <= Self.maxBytes else { return false }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    private static func key(for accountID: String) -> String {
        SHA256.hash(data: Data(accountID.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// Projeção do uso para disco. A origem, o plano e o erro nunca entram no cache.
struct SavedQuota: Codable, Equatable {
    let windows: [LimitWindow]
    let updatedAt: Date

    func isValid(at now: Date) -> Bool {
        let observed = updatedAt.timeIntervalSince1970
        return observed >= 0 && updatedAt <= now
            && (1...16).contains(windows.count)
            && Set(windows.map(\.kind)).count == windows.count
            && windows.allSatisfy(\.isValidQuotaWindow)
    }
}

extension Usage {
    func validatedQuota(at now: Date) -> SavedQuota? {
        guard let updatedAt else { return nil }
        let record = SavedQuota(windows: windows, updatedAt: updatedAt)
        return record.isValid(at: now) ? record : nil
    }
}

private extension LimitWindow {
    var isValidQuotaWindow: Bool {
        let reset = resetsAt?.timeIntervalSince1970 ?? 0
        return (0...100).contains(percent) && (0...253_402_300_799).contains(reset) && kind.isValidQuotaKind
    }
}

private extension WindowKind {
    var isValidQuotaKind: Bool {
        switch self {
        case .session(let hours): (0...23).contains(hours)
        case .days(let days): (1...6).contains(days)
        case .weekly: true
        case .weeklyModel(let name):
            (1...48).contains(name.utf8.count)
                && name.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || " -.".unicodeScalars.contains($0) }
        }
    }
}
