import Foundation
import Testing
@testable import NotchLimits

@MainActor
@Suite("Restore last known quotas")
struct QuotaRestoreTests {
    let dir = TempDir()
    let account = Account(name: "Private Account", glyph: .claude, provider: .claude(configDir: "/private/example-account"))
    let original = Date(timeIntervalSinceNow: -60).roundedToSecond
    let calls = APICalls()
    var directory: URL { URL(fileURLWithPath: dir.path) }
    var file: URL { directory.appendingPathComponent("quota-readings.json") }

    @Test func restartRestoresOnlyValidatedWindowsAndOriginalTimeForMatchingAccounts() async throws {
        let other = Account(name: "Other", glyph: .codex, provider: .codex(home: "/private/other-account"))
        let accounts = [account, other]
        let reading = Usage(
            windows: [window(.session(hours: 5), 27.5, resetsAt: original + 3600), window(.weeklyModel("Fable"), 44)],
            plan: "private-plan",
            updatedAt: original
        )
        let store = makeStore(accounts: accounts, local: { $0.id == other.id ? usage(minutesAgo: 5, percent: 76) : reading })
        await store.refresh(network: false)

        let persisted = try String(contentsOf: file, encoding: .utf8)
        for privateValue in ["/private/", "Private Account", "private-plan", "claude:", "codex:", "plan", "error"] {
            #expect(!persisted.contains(privateValue))
        }

        let restarted = makeStore(accounts: [other, account])
        let restored = try #require(restarted.usage[account.id])
        #expect(restored.isRestored)
        #expect(restored.updatedAt == original)
        #expect(restored.windows.map(\.kind) == [.session(hours: 5), .weeklyModel("Fable")])
        #expect(restored.windows.first?.percent == 27.5)
        #expect(restored.windows.first?.resetsAt == original + 3600)
        #expect(restored.plan == nil)
        #expect(restarted.usage[other.id]?.peak == 76)
        #expect(makeStore(enabled: false).usage.isEmpty)
    }

    @Test func restoredDataDoesNotSuppressRefreshSignalsOrRetryAfter() async throws {
        let quota = window(.session(hours: 5), 95, resetsAt: original + 3600)
        let reading = Usage(windows: [quota], updatedAt: original)
        await makeStore(local: { _ in reading }).refresh(network: false)
        let calls = calls
        let restarted = makeStore(remote: { _ in
            calls.hit()
            throw UsageError("rate limited", retryAfter: 300)
        })
        let now = Date()
        let restored = try #require(restarted.usage[account.id])
        let other = Account(name: "Other", glyph: .claude, provider: .claude(configDir: "/other"))
        let readings = [account.id: restored, other.id: usage(minutesAgo: 0, percent: 98, now: now)]
        #expect(bestAccountIDs(accounts: [account, other], usage: readings, now: now).isEmpty)
        #expect(pace(of: quota, in: restored, now: now) == nil)
        #expect(limitAlerts(previous: [:], accounts: [account], usage: readings, now: now).state.isEmpty)

        await restarted.refresh()
        await restarted.refresh(force: true)
        #expect(calls.value == 1)
        #expect(restarted.usage[account.id]?.peak == 95)
        #expect(restarted.usage[account.id]?.isRestored == true)
        #expect(restarted.usage[account.id]?.updatedAt == original)
        #expect(restarted.usage[account.id]?.visibleError == "rate limited")
        let persisted = try String(contentsOf: file, encoding: .utf8)
        #expect(!persisted.contains("rate limited"))
    }

    @Test func onlyARealReadingReplacesRestoredDataEvenWhenOlder() async {
        let reading = Usage(windows: [window(.weekly, 25)], updatedAt: original)
        await makeStore(local: { _ in reading }).refresh(network: false)
        let started = makeStore(remote: { _ in Usage(updatedAt: Date()) })
        await started.refresh()
        #expect(started.usage[account.id]?.isRestored == true)

        let older = Usage(windows: [window(.weekly, 50)], updatedAt: original - 180)
        let withLocal = makeStore(local: { _ in older })
        await withLocal.refresh()
        #expect(withLocal.usage[account.id]?.isRestored == false)
        #expect(withLocal.usage[account.id]?.updatedAt == older.updatedAt)
        #expect(withLocal.usage[account.id]?.peak == 50)
    }

    @Test func turningOffClearsOnlyCacheAndRestoredDataEvenDuringRefresh() async {
        let other = Account(name: "Other", glyph: .codex, provider: .codex(home: "/other"))
        let accounts = [account, other]
        await makeStore(accounts: accounts, local: { _ in usage(minutesAgo: 1) }).refresh(network: false)
        let unrelated = dir.write("accounts.json", "{}")
        let gate = Gate()
        let calls = calls
        let store = makeStore(
            accounts: accounts,
            local: { $0.id == other.id ? usage(minutesAgo: 1, percent: 32) : nil },
            remote: { _ in
                calls.hit()
                await gate.wait()
                throw UsageError("offline")
            }
        )
        await store.refresh(network: false)
        let refresh = Task { await store.refresh() }
        while !store.loading { await Task.yield() }
        store.setQuotaRestoration(false)
        gate.open()
        await refresh.value
        #expect(calls.value == 1)
        #expect(store.usage[account.id]?.windows.isEmpty == true)
        #expect(store.usage[other.id]?.peak == 32)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(FileManager.default.fileExists(atPath: unrelated))
    }

    @Test func enablingDoesNotHydrateAndSavesCurrentLiveReadings() async {
        await makeStore(local: { _ in usage(minutesAgo: 2, percent: 12) }).refresh(network: false)
        let store = makeStore(enabled: false, local: { _ in usage(minutesAgo: 1, percent: 28) })
        store.setQuotaRestoration(true)
        #expect(store.usage.isEmpty)
        await store.refresh(network: false)
        #expect(makeStore().usage[account.id]?.peak == 28)
        store.setQuotaRestoration(false)
        store.setQuotaRestoration(true)
        #expect(makeStore().usage[account.id]?.peak == 28)
    }

    @Test func invalidSuccessfulReadingLeavesTheLastGoodQuotaOnDisk() async {
        await makeStore(local: { _ in usage(minutesAgo: 2, percent: 12) }).refresh(network: false)
        let invalid = Usage(windows: [window(.weeklyModel("/private/model"), 81)], updatedAt: original)
        await makeStore(remote: { _ in invalid }).refresh()
        #expect(makeStore().usage[account.id]?.peak == 12)
    }

    @Test func corruptAndOversizedCacheFilesAreIgnored() throws {
        try Data("broken".utf8).write(to: file)
        #expect(makeStore().usage.isEmpty)
        try Data(repeating: 32, count: 600 * 1024).write(to: file)
        #expect(makeStore().usage.isEmpty)
    }

    @Test func decodedQuotaWindowsAreValidatedBeforeDisplay() async throws {
        await makeStore(local: { _ in usage(minutesAgo: 1, percent: 12.5) }).refresh(network: false)
        let valid = try String(contentsOf: file, encoding: .utf8)
        let malformed = valid.replacingOccurrences(of: "\"percent\":12.5", with: "\"percent\":125")
        try #require(malformed != valid)
        try Data(malformed.utf8).write(to: file)
        #expect(makeStore().usage.isEmpty)
    }

    private func makeStore(accounts: [Account]? = nil,
                           enabled: Bool = true,
                           local: @escaping (Account) -> Usage? = { _ in nil },
                           remote: @escaping (Account) async throws -> Usage = { _ in Usage() }) -> Store {
        Store(
            accounts: accounts ?? [account],
            local: local,
            remote: remote,
            autoRefresh: false,
            restoreQuotas: enabled,
            quotaCacheDirectory: directory
        )
    }
}

private extension Date {
    var roundedToSecond: Date { Date(timeIntervalSince1970: timeIntervalSince1970.rounded()) }
}
