import AppKit
import Foundation
import Testing
@testable import NotchLimits

@Suite("Live activity presentation")
@MainActor
struct LiveActivityTests {
    @Test func preemptedItemsResumeWithoutReplayingExpiredOnes() {
        let civil = Date(timeIntervalSinceReferenceDate: 100)
        let instant = ContinuousClock.now
        let focus = FocusTimerActivity(id: UUID(), activity: .pomodoro, interval: .focus, state: .paused(.seconds(90)))
        let meeting = WorkflowMeetingActivity(
            id: "meeting", phase: .inProgress, start: civil, end: civil + 2, title: "Private title", canJoin: true
        )
        let track = CatalogNowPlaying(id: UUID(), title: "Track", artist: nil, validUntil: instant + .seconds(3))
        let notice = InboxEvent(
            id: "notice", kind: .download, title: "Download", context: "Ready", admittedAt: instant, expiresAt: instant + .seconds(60)
        )
        let inbox = NotificationInboxSnapshot(isEnabled: true, items: [notice], indicatorUntil: notice.indicatorUntil)
        func project(_ timers: [FocusTimerActivity], elapsed: Int, clock: Bool = true) -> LiveActivityProjection {
            LiveActivityProjection(
                timers: timers,
                preferred: .pomodoro,
                meeting: meeting,
                track: track,
                inbox: inbox,
                clockEnabled: clock,
                accountCount: 1,
                civil: civil + Double(elapsed),
                instant: instant + .seconds(elapsed)
            )
        }
        let first = project([focus], elapsed: 0)
        #expect(first.mode == .focus)
        #expect(first.meeting?.id == meeting.id)
        #expect(first.track?.id == track.id)
        #expect(first.hasIndicator)
        #expect(project([], elapsed: 1).mode == .meeting)
        #expect(project([], elapsed: 2).mode == .music)
        #expect(project([], elapsed: 3).mode == .clock)
        #expect(project([], elapsed: 15, clock: false).mode == .rings)
        #expect(!project([], elapsed: 15).hasIndicator)
        #expect(project([], elapsed: 15).inbox.items.count == 1)
        #expect(project([], elapsed: 60).inbox.items.isEmpty)
    }

    @Test func menuIndicatorFitsInTheFallbackWithOrWithoutAccounts() {
        let ring = [(percent: Optional<Double>.none, glyph: Glyph.codex)]
        for items in [[], ring] {
            let normal = renderStrip(items)
            let alert = renderStrip(items, hasIndicator: true)
            #expect(normal.size.width > 0)
            #expect(normal.size == alert.size)
        }
    }

    @Test(arguments: NotchAppearance.allCases, [false, true])
    func quotaRoutePreservesPlacementAndUsesTheSameSummaryWidth(appearance: NotchAppearance, floating: Bool) async {
        let defaults = UserDefaults(suiteName: "live-activity-route-\(UUID())")!
        defaults.set(appearance.rawValue, forKey: NotchAppearance.preferenceKey)
        let account = Account(name: "Fixture", glyph: .codex, provider: .codex(home: "/fixture"))
        let timer = FocusTimer()
        timer.setOn(true)
        timer.start()
        let store = Store(
            accounts: [account],
            local: { _ in nil },
            autoRefresh: false,
            focusTimer: timer,
            activityDefaults: defaults
        )
        defer { store.stopLiveActivities() }
        let model = NotchModel()
        model.floating = floating
        store.setActivityHost(.notch, visible: true)
        let top = CGPoint(x: -220, y: 400)
        let before = model.windowFrame(topCenter: top, accountCount: 1, mode: store.activities.mode, reservesExpandedSpace: false)
        #expect(store.activityDestination(.quota(accountID: account.id))?.section == .quotas)
        let after = model.windowFrame(
            topCenter: top,
            accountCount: store.activities.accountCount,
            mode: store.activities.mode,
            reservesExpandedSpace: false
        )
        #expect(before == after)
        #expect(after.midX == top.x)
        #expect(after.width == (floating ? 112 : model.notchSize.width + 112))
        await store.setAccounts([]).value
        #expect(store.activityDestination(.quota(accountID: account.id)) == nil)
    }

    @Test func stationaryPointerCannotReleaseHandoff() {
        var hover = HoverState()
        let now = Date(timeIntervalSinceReferenceDate: 100)
        hover.dismiss()
        hover.geometryChanged()
        hover.update(inside: false, now: now, pointerMoved: false)
        hover.click()
        #expect(!hover.expanded)
        hover.update(inside: false, now: now + 1, pointerMoved: true)
        hover.click()
        #expect(hover.expanded)
    }

    @Test func stationaryPointerCannotEnterAfterResize() {
        var hover = HoverState()
        let now = Date(timeIntervalSinceReferenceDate: 100)
        hover.update(inside: true, now: now)
        hover.geometryChanged()
        hover.update(inside: true, now: now + 1, pointerMoved: false)
        #expect(!hover.expanded)
        hover.update(inside: true, now: now + 2, pointerMoved: true)
        #expect(!hover.expanded)
        hover.update(inside: true, now: now + 3, pointerMoved: false)
        #expect(hover.expanded)
    }
}

extension LiveActivityTests {
    @Test func closingOneHostRevokesItsCommandButKeepsPlaybackForTheOther() async throws {
        let gate = Gate()
        let process = CatalogMediaProcess(pid: 7, identity: NSObject())
        var started = false
        var delivered = false
        let player = CatalogMediaPlayer(backend: CatalogMediaTests.backend(process) { _, _, request, validity, _ in
            if request == .command(.next, requirePlaying: true) {
                started = true
                await gate.wait()
                delivered = validity.isValid
                return .success(.completed)
            }
            return .success(.playback(.playing(CatalogMediaTests.song), playing: true))
        })
        let store = Store(accounts: [], autoRefresh: false, mediaPlayer: player)
        defer { gate.open(); store.stopLiveActivities() }
        player.setPreferences(enabled: true, source: .music)
        #expect(player.nowPlaying == nil)
        store.setActivityHost(.menu, visible: true)
        store.setActivityHost(.keyboard, visible: true)
        await CatalogMediaTests.waitUntil { store.activities.track != nil }
        let track = try #require(store.activities.track)
        store.performActivityTransport(host: .menu, id: track.id, action: .next)
        await CatalogMediaTests.waitUntil { started }
        #expect(started)
        store.setActivityHost(.menu, visible: false)
        #expect(store.activities.track?.id == track.id)
        gate.open()
        await CatalogMediaTests.waitUntil { !player.busy }
        #expect(!delivered)
        store.setActivityHost(.keyboard, visible: false)
        #expect(store.activities.track == nil)
    }

    @Test func closingTheLastInboxRestoresUnreadAdmissionAndAccountRemovalInvalidatesItsRoute() async throws {
        let tools = ProtectedTools()
        tools.setInbox(true)
        let account = Account(name: "Local fixture", glyph: .codex, provider: .codex(home: "/fixture"))
        let store = Store(accounts: [account], local: { _ in nil }, autoRefresh: false, protectedTools: tools)
        defer { store.stopLiveActivities() }
        store.setActivityHost(.menu, visible: true)
        store.setActivityHost(.keyboard, visible: true)
        store.setActivityInbox(.keyboard, displayedIDs: [])
        store.setActivityHost(.menu, visible: false)
        let now = ContinuousClock.now
        var event = InboxEvent(
            id: "first", kind: .quotaReset, title: "Quota", context: "Reset", admittedAt: now, expiresAt: now + .seconds(60)
        )
        tools.receiveEvent(event)
        #expect(tools.notificationSnapshot.items.first?.isRead == true)
        store.setActivityHost(.keyboard, visible: false)
        event = InboxEvent(
            id: "second", kind: .quotaReset, title: "Quota", context: "Reset", admittedAt: now, expiresAt: now + .seconds(60)
        )
        tools.receiveEvent(event, accountID: account.id)
        #expect(tools.notificationSnapshot.items.first { $0.id == event.id }?.isRead == false)
        #expect(store.activityDestination(.quota(accountID: account.id)) == .quota(account.id))
        await store.setAccounts([]).value
        #expect(store.activityDestination(.quota(accountID: account.id)) == nil)
        #expect(!tools.notificationSnapshot.items.contains { $0.id == event.id })
    }
}

extension LiveActivityTests {
    @Test func onlyVisibleClockAndRunningTimerRequestHeaderTicks() {
        let instant = ContinuousClock.now
        var summary = LiveActivityProjection()
        #expect(summary.headerUpdates(expanded: false) == .static)
        summary.mode = .clock
        #expect(summary.headerUpdates(expanded: false) == .minutes)
        #expect(summary.headerUpdates(expanded: true) == .static)
        summary.mode = .focus
        summary.focus = FocusTimerActivity(id: UUID(), activity: .countdown, state: .paused(.seconds(5)))
        #expect(summary.headerUpdates(expanded: false) == .static)
        summary.focus = FocusTimerActivity(id: UUID(), activity: .countdown, state: .countingDown(until: instant + .seconds(5)))
        #expect(summary.headerUpdates(expanded: false) == .seconds)
        #expect(summary.headerUpdates(expanded: true) == .static)
    }

    @Test func inboxAccessibilityIdentifiesReadStateTypeAndEachQuotaTarget() {
        let instant = ContinuousClock.now
        let first = InboxEvent(id: "a", kind: .quotaWarning, title: "Account A", context: "90%", admittedAt: instant, expiresAt: instant)
        var second = InboxEvent(
            id: "b", kind: .quotaReset, title: "Account B", context: "New window", admittedAt: instant, expiresAt: instant
        )
        second.isRead = true
        #expect(first.accessibilityStatus.contains(tr("Unread", "Não lida", "No leída")))
        #expect(second.accessibilityStatus.contains(tr("Read", "Lida", "Leída")))
        #expect(first.accessibilityStatus.contains(first.kind.title))
        #expect(first.accessibilityStatus.contains(first.context))
        #expect(InboxAction.viewQuota.accessibilityTitle(for: first).contains(first.title))
        #expect(InboxAction.viewQuota.accessibilityTitle(for: second).contains(second.title))
    }
}
