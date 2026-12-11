import Foundation
import Testing
@testable import NotchLimits

@MainActor
private final class MediaClock {
    var now = ContinuousClock.now
    private(set) var waits: [ContinuousClock.Instant: Gate] = [:]

    func sleep(until deadline: ContinuousClock.Instant) async throws {
        guard !Task.isCancelled, now < deadline else { return }
        let gate = Gate()
        waits[deadline]?.open()
        waits[deadline] = gate
        await gate.wait()
    }

    func advance(by seconds: Int) {
        now += .seconds(seconds)
        for deadline in waits.keys.filter({ $0 <= now }) {
            waits.removeValue(forKey: deadline)?.open()
        }
    }

    func finish() {
        waits.values.forEach { $0.open() }
        waits.removeAll()
    }
}

extension CatalogMediaTests {
    @Test func pollingKeepsTheSessionAcrossTrackChangesButCreatesANewOneAfterPause() async throws {
        let clock = MediaClock()
        let process = CatalogMediaProcess(pid: 8, identity: NSObject())
        let secondTrack = CatalogTrack(title: "Nightfall", subtitle: nil, active: true)
        var readings: [CatalogMediaResponse] = [
            .playback(.playing(Self.song), playing: true),
            .playback(.playing(secondTrack), playing: true),
            .playback(.unavailable(.nothingPlaying), playing: false),
            .playback(.playing(secondTrack), playing: true),
        ]
        let player = CatalogMediaPlayer(
            backend: Self.backend(process) { _, _, _, _, _ in
                readings.isEmpty ? .failure(.nothingPlaying) : .success(readings.removeFirst())
            },
            now: { clock.now },
            sleep: clock.sleep
        )
        defer { player.tearDown(); clock.finish() }
        player.setPreferences(enabled: true, source: .music)
        player.setPresentationDemand(upperSurfaceVisible: true, detailVisible: false)
        await Self.waitUntil { player.nowPlaying != nil && clock.waits[clock.now + .seconds(3)] != nil }
        let initialID = try #require(player.nowPlaying?.id)
        clock.advance(by: 2)
        #expect(readings.count == 3)
        clock.advance(by: 1)
        await Self.waitUntil { player.nowPlaying?.title == "Nightfall" && clock.waits[clock.now + .seconds(3)] != nil }
        #expect(player.nowPlaying?.id == initialID)
        clock.advance(by: 3)
        await Self.waitUntil { player.nowPlaying == nil && clock.waits[clock.now + .seconds(3)] != nil }
        clock.advance(by: 3)
        await Self.waitUntil { player.nowPlaying != nil }
        #expect(player.nowPlaying?.id != initialID)
    }

    @Test func anInFlightReadCannotKeepAnExpiredSampleOrRenewItAfterItsDeadline() async throws {
        let clock = MediaClock()
        let pending = Gate()
        let process = CatalogMediaProcess(pid: 8, identity: NSObject())
        var reads = 0
        let player = CatalogMediaPlayer(
            backend: Self.backend(process) { _, _, _, _, _ in
                reads += 1
                if reads == 2 { await pending.wait() }
                return .success(.playback(.playing(Self.song), playing: true))
            },
            now: { clock.now },
            sleep: clock.sleep
        )
        defer { player.tearDown(); clock.finish(); pending.open() }
        player.setPreferences(enabled: true, source: .music)
        player.setPresentationDemand(upperSurfaceVisible: true, detailVisible: true)
        await Self.waitUntil { player.nowPlaying != nil && clock.waits.count == 2 }
        let original = try #require(player.nowPlaying)
        clock.advance(by: 3)
        await Self.waitUntil { reads == 2 }
        clock.advance(by: 7)
        await Self.waitUntil { player.nowPlaying == nil }
        player.performNowPlaying(id: original.id, action: .next)
        #expect(player.busy)
        clock.advance(by: 3)
        pending.open()
        await Self.waitUntil { !player.busy && clock.waits[clock.now + .seconds(3)] != nil }
        #expect(player.nowPlaying == nil)
        clock.advance(by: 3)
        await Self.waitUntil { player.nowPlaying != nil }
        #expect(player.nowPlaying?.id != original.id)
    }

    @Test func hidingTheLastDetailInvalidatesPendingTransportWithoutStoppingTheUpperSurface() async throws {
        let held = Gate()
        let process = CatalogMediaProcess(pid: 9, identity: NSObject())
        var reservations = 0
        var sent = 0
        let player = CatalogMediaPlayer(
            backend: Self.backend(process) { _, _, request, validity, _ in
                if request == .command(.next, requirePlaying: true) {
                    reservations += 1
                    await held.wait()
                    if validity.isValid { sent += 1 }
                    return .success(.completed)
                }
                return .success(.playback(.playing(Self.song), playing: true))
            }
        )
        defer { player.tearDown(); held.open() }
        player.setPreferences(enabled: true, source: .music)
        player.setPresentationDemand(upperSurfaceVisible: true, detailVisible: true)
        await Self.waitUntilIdle(player)
        let id = try #require(player.nowPlaying?.id)
        player.performNowPlaying(id: id, action: .next)
        player.performNowPlaying(id: id, action: .next)
        await Self.waitUntil { reservations == 1 }
        player.setPresentationDemand(upperSurfaceVisible: true, detailVisible: false)
        held.open()
        await Self.waitUntilIdle(player)
        #expect(sent == 0)
        #expect(reservations == 1)
        #expect(player.nowPlaying?.id == id)
    }

    @Test func explicitAuthorizationSurvivesItsOwnPanelDismissalWithoutReadingAfterward() async {
        let process = CatalogMediaProcess(pid: 9, identity: NSObject())
        var requests: [CatalogMediaRequest] = []
        let player = CatalogMediaPlayer(
            backend: Self.backend(process) { _, _, request, validity, _ in
                requests.append(request)
                #expect(validity.isValid)
                return request == .authorize ? .success(.completed) : .failure(.needsPermission)
            }
        )
        defer { player.tearDown() }
        player.setPreferences(enabled: true, source: .music)
        player.setManualDemand(true)
        player.setPresentationDemand(upperSurfaceVisible: false, detailVisible: true)
        await Self.waitUntilIdle(player)
        player.performManual(.authorize) {
            player.setPresentationDemand(upperSurfaceVisible: false, detailVisible: false)
        }
        await Self.waitUntilIdle(player)
        #expect(requests == [.read(includeManualDetails: true), .authorize])
        #expect(player.nowPlaying == nil)
    }

    @Test func ambiguousSourceWaitsAndTheOldProcessCannotPublishAfterPIDReuse() async throws {
        let held = Gate()
        let first = CatalogMediaProcess(pid: 9, identity: NSObject())
        let second = CatalogMediaProcess(pid: 10, identity: NSObject())
        let successor = CatalogMediaProcess(pid: first.pid, identity: NSObject())
        var running = [first, second]
        var observer: (@MainActor (String) -> Void)?
        var queried: [CatalogMediaProcess] = []
        let newTrack = CatalogTrack(title: "The Next Morning", subtitle: nil, active: true)
        let backend = CatalogMediaBackend(
            running: { _ in running },
            isInstalled: { _ in
                Issue.record("Passive observation checked for an installed app")
                return true
            },
            watch: {
                observer = $0
                return { observer = nil }
            },
            access: { _, process, _, _, _ in
                queried.append(process)
                if process == first { await held.wait() }
                let track = process == first ? Self.song : newTrack
                return .success(.playback(.playing(track), playing: true))
            }
        )
        let player = CatalogMediaPlayer(backend: backend)
        defer { player.tearDown(); held.open() }
        player.setPreferences(enabled: true, source: .music)
        player.setPresentationDemand(upperSurfaceVisible: true, detailVisible: false)
        let changed = try #require(observer)
        #expect(queried.isEmpty)
        running = [first]
        changed("com.apple.Music")
        await Self.waitUntil { queried == [first] }
        running = [successor]
        changed("com.apple.Music")
        #expect(player.busy)
        #expect(queried == [first])
        held.open()
        await Self.waitUntil { player.nowPlaying?.title == "The Next Morning" }
        #expect(queried == [first, successor])
        running = []
        changed("com.apple.Music")
        #expect(player.nowPlaying == nil)
        player.tearDown()
        player.tearDown()
        #expect(observer == nil)
    }

    @Test func transportTimeoutIsConfirmedWithALaterReadWithoutReissuingTheCommand() async throws {
        let process = CatalogMediaProcess(pid: 9, identity: NSObject())
        var requests: [CatalogMediaRequest] = []
        let player = CatalogMediaPlayer(
            backend: Self.backend(process) { _, _, request, _, _ in
                requests.append(request)
                if case .command = request { return .failure(.failed(-1712)) }
                return .success(.playback(.playing(Self.song), playing: true))
            }
        )
        defer { player.tearDown() }
        player.setPreferences(enabled: true, source: .music)
        player.setPresentationDemand(upperSurfaceVisible: false, detailVisible: true)
        await Self.waitUntilIdle(player)
        let sample = try #require(player.nowPlaying)
        player.performNowPlaying(id: sample.id, action: .previous)
        await Self.waitUntilIdle(player)
        #expect(requests == [
            .read(includeManualDetails: false),
            .command(.previous, requirePlaying: true),
            .read(includeManualDetails: false),
        ])
        #expect(player.nowPlaying?.id == sample.id)
        #expect(player.feedback == .failed(-1712))
    }

    static func backend(_ process: CatalogMediaProcess, access: @escaping CatalogMediaBackend.Access) -> CatalogMediaBackend {
        CatalogMediaBackend(running: { _ in [process] }, isInstalled: { _ in true }, watch: { _ in {} }, access: access)
    }

    static func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<400 {
            if condition() { return }
            await Task.yield()
        }
        Issue.record("Scheduler condition did not become true")
    }
}
