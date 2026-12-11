import Foundation
import Testing
@testable import NotchLimits

@MainActor
@Suite("Local quota history")
struct QuotaHistoryTests {
    private let now = Date(timeIntervalSince1970: 1_800_057_600)
    private let claude = Account(name: "Claude", glyph: .claude, provider: .claude(configDir: "/fixture/.claude"))
    private let codex = Account(name: "Codex", glyph: .codex, provider: .codex(home: "/fixture/.codex"))
    private let defaults = UserDefaults(suiteName: "quota-history-\(UUID().uuidString)")!
    private let dir = TempDir()
    private var file: URL { URL(fileURLWithPath: dir.path).appendingPathComponent("quota-history.json") }
    private var fileExists: Bool { FileManager.default.fileExists(atPath: file.path) }

    @Test func startsOffAndOnlyKeepsTheHighestReadingForEachAccountAndDay() {
        let history = makeHistory()
        history.record(accounts: [claude], usage: [claude.id: reading(95)], at: now)
        #expect(!history.isOn)
        #expect(!fileExists)

        history.setOn(true, at: now - 60)
        history.record(accounts: [claude, codex], usage: [claude.id: reading(80), codex.id: reading(31)], at: now)
        history.record(accounts: [claude, codex], usage: [claude.id: reading(42)], at: now + 1)

        let reopened = makeHistory()
        #expect(reopened.isOn)
        #expect(reopened.days(for: claude.id, at: now).map(\.percent) == [nil, nil, nil, nil, nil, nil, 80])
        #expect(reopened.days(for: codex.id, at: now).compactMap(\.percent) == [31])
        #expect(reopened.days(for: "unknown", at: now).isEmpty)
    }

    @Test func usesTheReadingDayInUTCAndPrunesDaysAndHiddenAccountsOnRefresh() {
        let history = makeHistory()
        let day: TimeInterval = 86_400
        history.setOn(true, at: now - 8 * day)
        history.record(accounts: [claude, codex], usage: [claude.id: reading(76), codex.id: reading(12)], at: now)
        let beforeMidnight = reading(51, at: now + day - 1)
        history.record(accounts: [claude], usage: [claude.id: beforeMidnight], at: now + day)
        history.record(accounts: [claude], usage: [claude.id: reading(33, at: now + 3 * day)], at: now + 3 * day)

        #expect(history.days(for: claude.id, at: now + 3 * day).map(\.percent) == [nil, nil, nil, 76, nil, nil, 33])
        #expect(history.days(for: codex.id, at: now + 3 * day).isEmpty)

        history.record(accounts: [claude], usage: [:], at: now + 7 * day)
        #expect(makeHistory(at: now + 7 * day).days(for: claude.id, at: now + 7 * day).map(\.percent) == [nil, nil, 33, nil, nil, nil, nil])
        history.record(accounts: [claude], usage: [:], at: now + 10 * day)
        #expect(!fileExists)
    }

    @Test func rejectsStaleErroredExpiredInvalidAndHiddenReadings() {
        let history = makeHistory()
        history.setOn(true, at: now - 3600)
        let hidden = Account(name: codex.name, glyph: codex.glyph, provider: codex.provider, enabled: false)
        var errored = reading(70)
        errored.error = "fixture error"
        let expired = Usage(windows: [window(.weekly, 89, resetsAt: now)], updatedAt: now)
        let stale = reading(73, at: now - 901)
        var restored = reading(96)
        restored.isRestored = true

        for invalid in [errored, expired, stale, restored, reading(.nan), reading(-1), reading(31, at: now + 1), Usage(updatedAt: now)] {
            history.record(accounts: [claude, hidden], usage: [claude.id: invalid, hidden.id: reading(42)], at: now)
        }

        #expect(!fileExists)
        #expect(history.days(for: claude.id, at: now).isEmpty)
        #expect(history.days(for: hidden.id, at: now).isEmpty)
    }

    @Test func clearAndDisableRemoveTheFileAndBlockReplayOfEarlierReadings() {
        let history = makeHistory()
        history.setOn(true, at: now - 60)
        history.record(accounts: [claude], usage: [claude.id: reading(80)], at: now)
        #expect(fileExists)

        history.clear(at: now + 1)
        #expect(history.isOn)
        #expect(!fileExists)
        let reopened = makeHistory()
        reopened.record(accounts: [claude], usage: [claude.id: reading(80)], at: now + 2)
        #expect(!fileExists)
        reopened.record(accounts: [claude], usage: [claude.id: reading(30, at: now + 3)], at: now + 3)
        #expect(fileExists)

        reopened.setOn(false, at: now + 4)
        #expect(!fileExists)
        #expect(!makeHistory().isOn)
        reopened.record(accounts: [claude], usage: [claude.id: reading(99, at: now + 5)], at: now + 5)
        #expect(!fileExists)
    }

    @Test func disablingDoesNotRemoveAnUnexpectedDirectory() {
        let history = makeHistory()
        history.setOn(true, at: now - 60)
        let nested = dir.write("quota-history.json/keep.txt", "unrelated")

        history.setOn(false, at: now)
        #expect(!history.isOn)
        #expect(history.error != nil)
        #expect(FileManager.default.fileExists(atPath: nested))

        history.setOn(true, at: now + 1)
        #expect(!history.isOn)
        #expect(FileManager.default.fileExists(atPath: nested))
    }

    @Test func refreshStoresTheLargestQuotaWindowOnlyForVisibleAccounts() async {
        let history = makeHistory()
        let refreshTime = Date()
        history.setOn(true, at: refreshTime - 60)
        let data = Usage(windows: [window(.weekly, 25), window(.session(hours: 5), 66)], updatedAt: refreshTime)
        let hidden = Account(name: codex.name, glyph: codex.glyph, provider: codex.provider, enabled: false)
        let store = Store(accounts: [claude, hidden], local: { _ in data }, remote: { _ in Usage() }, history: history, autoRefresh: false)

        await store.refresh(network: false)

        #expect(history.days(for: claude.id, at: refreshTime).compactMap(\.percent) == [66])
        #expect(history.days(for: hidden.id, at: refreshTime).isEmpty)
    }

    private func makeHistory(at date: Date? = nil) -> QuotaHistory {
        QuotaHistory(file: file, defaults: defaults, now: date ?? now)
    }

    private func reading(_ percent: Double, at: Date? = nil) -> Usage {
        Usage(windows: [window(.weekly, percent)], updatedAt: at ?? now)
    }
}
