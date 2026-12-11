import AVFoundation
import CoreAudio
import Foundation
import Testing
@testable import NotchLimits

@MainActor
@Suite("Protected tools")
struct ProtectedToolsTests {
    @Test func prunesInboxAndIndicatorAtTheirExactDeadlines() {
        let start = ContinuousClock.now
        var now = start
        let tools = ProtectedTools(now: { now })
        tools.setInbox(true)
        tools.receiveEvent(event("command", at: start))
        #expect(tools.notificationSnapshot.indicatorUntil == start + .seconds(15))
        now = start + .seconds(15)
        tools.reconcileNotices()
        #expect(tools.notificationSnapshot.indicatorUntil == nil)
        #expect(tools.notificationSnapshot.items.count == 1)
        now = start + .seconds(60)
        tools.reconcileNotices()
        #expect(tools.notificationSnapshot.items.isEmpty)
    }

    @Test func coalescesWithoutRenewingAndIgnoresReplayAfterClear() {
        let start = ContinuousClock.now
        var now = start
        let tools = ProtectedTools(now: { now })
        tools.setInbox(true)
        let original = event("command", at: start)
        tools.receiveEvent(original)
        tools.setInboxPresented(true, displayedIDs: ["command"])
        tools.setInboxPresented(false, displayedIDs: [])
        now = start + .seconds(2)
        tools.receiveEvent(event(original.id, at: start + .seconds(1)))
        #expect(tools.notificationSnapshot.items.first?.expiresAt == original.expiresAt)
        #expect(tools.notificationSnapshot.items.first?.isRead == true)
        tools.clearNotices()
        tools.receiveEvent(original)
        #expect(tools.notificationSnapshot.items.isEmpty)
    }

    @Test func quotaEventRoutesToItsAccountAndIsInvalidatedOnRemoval() throws {
        let tools = ProtectedTools()
        tools.setInbox(true)
        let account = Account(name: "Fixture", glyph: .claude, provider: .claude(configDir: "/private-fixture"))
        let now = Date(timeIntervalSince1970: 100)
        let notifier = LimitNotifier(
            isOn: { false },
            deliver: { _ in Issue.record("Banner is disabled") },
            clock: { now },
            quotaEvent: { tools.receiveQuotaEvent($0) }
        )
        notifier.update(accounts: [account], usage: [account.id: usage(minutesAgo: 0, percent: 85, now: now)])
        notifier.update(accounts: [account], usage: [account.id: usage(minutesAgo: 0, percent: 95, now: now)])
        let item = try #require(tools.notificationSnapshot.items.first)
        #expect(!item.id.contains("private-fixture"))
        #expect(tools.performInboxAction(id: item.id, action: .viewQuota, beforeHandoff: {}) == .route(.quota(accountID: account.id)))
        tools.invalidateQuotaNotices(except: [])
        #expect(tools.performInboxAction(id: item.id, action: .viewQuota, beforeHandoff: {}) == .unavailable)
    }

    @Test func onlyAnExplicitlyPresentedInboxMarksDisplayedItemsRead() {
        let start = ContinuousClock.now
        let tools = ProtectedTools(now: { start })
        tools.setInbox(true)
        tools.receiveEvent(event("a", at: start))
        tools.receiveEvent(event("b", at: start))
        tools.reconcileNotices()
        #expect(tools.notificationSnapshot.items.allSatisfy { !$0.isRead })
        tools.setInboxPresented(true, displayedIDs: ["a"])
        tools.receiveEvent(event("c", at: start))
        #expect(tools.notificationSnapshot.items.filter(\.isRead).map(\.id) == ["a", "c"])
        tools.setInboxPresented(false, displayedIDs: [])
        tools.receiveEvent(event("d", at: start))
        #expect(tools.notificationSnapshot.items.filter(\.isRead).map(\.id) == ["a", "c"])
    }

    @Test func evictionAndToggleKeepDeduplicationUntilOriginalExpiry() {
        let start = ContinuousClock.now
        var now = start
        let tools = ProtectedTools(now: { now })
        tools.setInbox(true)
        now = start + .seconds(10)
        for index in 0...6 { tools.receiveEvent(event(String(index), at: start + .seconds(index))) }
        #expect(tools.notificationSnapshot.items.map(\.id) == ["6", "5", "4", "3", "2", "1"])
        tools.receiveEvent(event("0", at: start))
        #expect(!tools.notificationSnapshot.items.contains { $0.id == "0" })
        tools.setInbox(false)
        tools.receiveEvent(event("disabled", at: start))
        tools.setInbox(true)
        tools.receiveEvent(event("1", at: start + .seconds(1)))
        tools.receiveEvent(event("disabled", at: start))
        #expect(tools.notificationSnapshot.items.isEmpty)
    }

    @Test func actionDismissesOnlyOnValidHandoffAndPreventsReentry() {
        let start = ContinuousClock.now
        let tools = ProtectedTools(now: { start })
        tools.setInbox(true)
        var item = event("file", at: start)
        item.action = .revealDownload
        var effects = 0
        tools.receiveEvent(item) { handoff in
            guard handoff() else { return .unavailable }
            effects += 1
            return .handedOff
        }
        let result = tools.performInboxAction(id: item.id, action: .revealDownload) {
            #expect(tools.performInboxAction(id: item.id, action: .revealDownload, beforeHandoff: {}) == .unavailable)
            tools.setInboxSessionActive(false)
        }
        #expect(result == .unavailable)
        #expect(effects == 0)
        #expect(tools.notificationSnapshot.items.isEmpty)
        tools.setInboxSessionActive(true)
        #expect(tools.notificationSnapshot.actionError != nil)
        #expect(tools.notificationSnapshot.items.first?.availability == .unavailable)
    }

    @Test func oneDeadlineTracksTheNextVisibleChangeAndRejectsCanceledCallbacks() {
        let start = ContinuousClock.now
        var now = start
        var deadlines: [ContinuousClock.Instant] = []
        var callbacks: [@MainActor () -> Void] = []
        var cancellations = 0
        let tools = ProtectedTools(now: { now }, schedule: { date, fire in
            deadlines.append(date)
            callbacks.append(fire)
            return { cancellations += 1 }
        })
        tools.setInbox(true)
        tools.receiveEvent(event("a", at: start))
        now = start + .seconds(3)
        tools.receiveEvent(event("b", at: now))
        #expect(deadlines == [start + .seconds(15), start + .seconds(18)])
        #expect(cancellations == 1)
        callbacks[0]()
        #expect(deadlines.count == 2)
        now = start + .seconds(18)
        callbacks[1]()
        #expect(tools.notificationSnapshot.indicatorUntil == nil)
        #expect(deadlines.last == start + .seconds(60))
        tools.clearNotices()
        #expect(cancellations == 2)
        callbacks[2]()
        #expect(tools.notificationSnapshot.items.isEmpty)
    }

    private func event(_ id: String, at instant: ContinuousClock.Instant) -> InboxEvent {
        InboxEvent(id: id, kind: .command, title: "Fixture", context: "0", admittedAt: instant, expiresAt: instant + .seconds(60))
    }
    @Test func quotaInboxAndSoundsHaveIndependentOptInsAndClearOnDisable() {
        var sounds: [QuotaNoticeKind] = []
        let tools = ProtectedTools(play: { sounds.append($0) })
        let notice = Notice(id: "test", title: "Example", body: "90%")
        tools.receive(notice, kind: .nearLimit)
        #expect(tools.notices.isEmpty)
        #expect(sounds.isEmpty)

        tools.setInbox(true)
        tools.receive(notice, kind: .nearLimit)
        #expect(tools.notices == [notice])
        #expect(sounds.isEmpty)

        tools.setSound(.nearLimit, on: true)
        tools.receive(notice, kind: .reset)
        tools.receive(notice, kind: .nearLimit)
        #expect(sounds == [.nearLimit])
        #expect(tools.notices == [notice])

        tools.setInbox(false)
        #expect(tools.notices.isEmpty)
        tools.receive(notice, kind: .nearLimit)
        #expect(sounds == [.nearLimit, .nearLimit])
        #expect(tools.notices.isEmpty)
    }
}

extension ProtectedToolsTests {
    @Test func disabledPresentationCannotStartMeetingAndDisablingEndsIt() {
        let tools = ProtectedTools()
        let now = Date(timeIntervalSince1970: 100)
        tools.toggleMeeting(at: now)
        #expect(tools.meetingStart == nil)
        tools.setPresentation(true)
        tools.toggleMeeting(at: now)
        #expect(tools.meetingStart == now)
        tools.setPresentation(false)
        #expect(tools.meetingStart == nil)
    }

    @Test func cameraNeverPromptsOnStartAndGrantRequiresAnotherAction() async {
        var status: AVAuthorizationStatus = .notDetermined
        var requests = 0
        var starts = 0
        var stops = 0
        let camera = ProtectedCamera(
            authorization: { status },
            request: { requests += 1; status = .authorized; return true },
            startCapture: { starts += 1; return true },
            stopCapture: { stops += 1 }
        )

        await camera.start()
        #expect(camera.phase == .needsPermission)
        #expect(requests == 0)
        #expect(starts == 0)
        await camera.requestPermission()
        #expect(camera.phase == .ready)
        #expect(requests == 1)
        #expect(starts == 0)
        await camera.start()
        #expect(camera.phase == .running)
        camera.stop()
        #expect(stops == 1)
        #expect(camera.phase == .ready)
    }

    @Test func cameraStopsOnFocusLossAndRequiresAnotherStart() async {
        var starts = 0
        var stops = 0
        let camera = ProtectedCamera(
            authorization: { .authorized },
            request: { false },
            startCapture: { starts += 1; return true },
            stopCapture: { stops += 1 }
        )
        await camera.start()
        camera.setFocused(false)
        #expect(stops == 1)
        #expect(camera.phase == .ready)
        await camera.start()
        #expect(starts == 1)
        camera.setFocused(true)
        #expect(starts == 1)
        await camera.start()
        #expect(starts == 2)
    }

    @Test func cameraWithoutBundlePurposeNeverRequestsOrStarts() async {
        let camera = ProtectedCamera(
            authorization: { nil },
            request: { Issue.record("Missing camera purpose"); return false },
            startCapture: { Issue.record("Missing camera purpose"); return false },
            stopCapture: {}
        )
        await camera.requestPermission()
        await camera.start()
        #expect(camera.phase == .unavailable)
    }

    @Test func cameraDenialAndRestrictionsNeverStartCapture() async {
        var status: AVAuthorizationStatus = .notDetermined
        var starts = 0
        var requests = 0
        let camera = ProtectedCamera(
            authorization: { status },
            request: { requests += 1; status = .denied; return false },
            startCapture: { starts += 1; return true },
            stopCapture: {}
        )
        await camera.requestPermission()
        await camera.start()
        #expect(camera.phase == .denied)
        status = .restricted
        await camera.requestPermission()
        await camera.start()
        #expect(camera.phase == .denied)
        #expect(requests == 1)
        #expect(starts == 0)
    }

    @Test func cameraCloseCancelsAnOutstandingGrantAndRejectsQueuedStarts() async {
        var status: AVAuthorizationStatus = .notDetermined
        var camera: ProtectedCamera?
        var starts = 0
        camera = ProtectedCamera(
            authorization: { status },
            request: {
                camera?.close()
                status = .authorized
                return true
            },
            startCapture: { starts += 1; return true },
            stopCapture: {}
        )
        await camera?.requestPermission()
        await camera?.start()
        #expect(starts == 0)
        #expect(camera?.phase != .running)
        camera = nil
    }

    @Test func quotaCrossingCanReachTheInboxWithoutSystemAuthorization() {
        let tools = ProtectedTools()
        tools.setInbox(true)
        let account = Account(name: "Fixture", glyph: .claude, provider: .claude(configDir: "/fixture"))
        let now = Date(timeIntervalSince1970: 100)
        let notifier = LimitNotifier(
            isOn: { false },
            deliver: { _ in Issue.record("System delivery is disabled") },
            clock: { now },
            inApp: { tools.receive($0, kind: $1) }
        )
        notifier.update(accounts: [account], usage: [account.id: usage(minutesAgo: 0, percent: 85, now: now)])
        #expect(tools.notices.isEmpty)
        notifier.update(accounts: [account], usage: [account.id: usage(minutesAgo: 0, percent: 95, now: now)])
        #expect(tools.notices.count == 1)
    }

    @Test func microphoneRefusesAChangedOrReadOnlyDevice() {
        var writes: [Bool] = []
        var current = InputMute.State(device: 1, muted: false, canSet: true)
        let input = InputMute(read: { current }, write: { _, muted in
            writes.append(muted)
            current = .init(device: 2, muted: muted, canSet: true)
            return true
        })
        let old = current
        current = .init(device: 2, muted: false, canSet: false)
        #expect(input.setMuted(true, expected: old) == false)
        #expect(input.setMuted(true, expected: current) == false)
        #expect(writes.isEmpty)

        current = .init(device: 2, muted: false, canSet: true)
        #expect(input.setMuted(true, expected: current))
        #expect(writes == [true])
    }

    @Test func cuesSkipEmptyLinesAndPlaybackStopsAtTheEnd() {
        var script = TeleprompterScript("  First cue   \n\n  Second cue \n")
        #expect(script.cues == ["First cue", "Second cue"])
        script.isPlaying = true
        script.tick()
        #expect(script.position == 1)
        #expect(script.isPlaying)
        script.tick()
        #expect(script.position == 1)
        #expect(!script.isPlaying)
        script.move(by: -1)
        #expect(script.position == 0)
    }
}
