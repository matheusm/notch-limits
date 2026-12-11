import CryptoKit
import Darwin
import Foundation
import SwiftUI

struct DailyQuotaPeak: Identifiable {
    var id: Date { day }
    let day: Date
    let percent: Double?
}

/// Um pico por conta visível e dia UTC. A preferência guarda desde quando novas leituras podem entrar.
@MainActor
final class QuotaHistory: ObservableObject {
    private static let preferenceKey = "quotaHistorySince"
    static let timeZone = TimeZone.gmt
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }()

    @Published private(set) var isOn: Bool
    @Published private(set) var error: String?
    @Published private var peaks: [String: [Date: Double]] = [:]
    private let file: URL?
    private let defaults: UserDefaults?
    private var since: Date?

    init(file: URL? = nil, defaults: UserDefaults? = nil, now: Date = Date()) {
        self.file = file
        self.defaults = defaults
        since = defaults?.object(forKey: Self.preferenceKey) as? Date
        isOn = since != nil
        guard let file, FileManager.default.fileExists(atPath: file.path) else { return }
        do {
            if isOn {
                peaks = try JSONDecoder().decode([String: [Date: Double]].self, from: Data(contentsOf: file))
                let recent = peaks.reduce(into: [String: [Date: Double]]()) { result, entry in
                    result[entry.key] = Self.recentPeaks(entry.value, at: now)
                }
                if recent != peaks { save(recent) }
            } else {
                try deleteFile()
            }
        } catch {
            showFileError()
        }
    }

    func setOn(_ on: Bool, at now: Date = Date()) {
        guard on else {
            setSince(nil)
            erase()
            return
        }
        if !isOn, erase() { setSince(now) }
    }

    func clear(at now: Date = Date()) {
        guard isOn, erase() else { return }
        setSince(now)
    }

    func days(for accountID: String, at now: Date) -> [DailyQuotaPeak] {
        guard isOn, let account = peaks[Self.key(for: accountID)] else { return [] }
        let days = Self.recentDays(at: now).map { DailyQuotaPeak(day: $0, percent: account[$0]) }
        return days.contains { $0.percent != nil } ? days : []
    }

    func record(accounts: [Account], usage: [String: Usage], at now: Date = Date()) {
        guard let since else { return }
        var next: [String: [Date: Double]] = [:]
        for account in accounts where account.enabled {
            let key = Self.key(for: account.id)
            var daily = Self.recentPeaks(peaks[key] ?? [:], at: now) ?? [:]
            if let reading = usage[account.id], let peak = Self.livePeak(reading, since: since, at: now) {
                daily[peak.day] = max(daily[peak.day] ?? peak.percent, peak.percent)
            }
            if !daily.isEmpty { next[key] = daily }
        }
        guard next != peaks else { return }
        save(next)
    }

    private static func livePeak(_ reading: Usage, since: Date, at now: Date) -> (day: Date, percent: Double)? {
        guard reading.error == nil, reading.isUsable(at: now), let observed = reading.updatedAt, observed > since, observed <= now,
              reading.windows.allSatisfy({ $0.percent.isFinite && $0.percent >= 0 && ($0.resetsAt.map { $0 > now } ?? true) }),
              let peak = reading.peak else { return nil }
        return (calendar.startOfDay(for: observed), peak)
    }

    private static func key(for accountID: String) -> String {
        Data(SHA256.hash(data: Data(accountID.utf8))).base64EncodedString()
    }

    private static func recentPeaks(_ values: [Date: Double], at now: Date) -> [Date: Double]? {
        let days = recentDays(at: now)
        let recent = values.filter { days.contains($0.key) && $0.value.isFinite && $0.value >= 0 }
        return recent.isEmpty ? nil : recent
    }

    private static func recentDays(at now: Date) -> [Date] {
        let today = calendar.startOfDay(for: now)
        return (-6...0).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
    }

    private func setSince(_ since: Date?) {
        self.since = since
        defaults?.set(since, forKey: Self.preferenceKey)
        isOn = since != nil
    }

    @discardableResult
    private func erase() -> Bool {
        do {
            try deleteFile()
            peaks = [:]
            error = nil
            return true
        } catch {
            showFileError()
            return false
        }
    }

    private func save(_ next: [String: [Date: Double]]) {
        do {
            if let file, !next.isEmpty {
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(next).write(to: file, options: .atomic)
            } else if next.isEmpty {
                try deleteFile()
            }
            peaks = next
            error = nil
        } catch {
            showFileError()
        }
    }

    private func deleteFile() throws {
        guard let file else { return }
        // unlink nunca apaga um diretório no caminho reservado ao arquivo.
        guard unlink(file.path) != 0, errno != ENOENT else { return }
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    private func showFileError() {
        error = tr(
            "Couldn't update the local quota history file.",
            "Não foi possível atualizar o arquivo local de histórico de cotas.",
            "No se pudo actualizar el archivo local del historial de cuotas."
        )
    }
}
