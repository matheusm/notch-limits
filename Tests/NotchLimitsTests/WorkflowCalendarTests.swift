import Foundation
import Testing
@testable import NotchLimits

@MainActor
@Suite struct WorkflowCalendarTests {
    @Test func civilBoundariesPublishWithoutRefetchingAndSkipMissedPhases() async {
        let fixture = CalendarFixture()
        let model = fixture.model()
        await model.refresh()
        #expect(model.calendarStatus == .ready)
        #expect(model.liveMeeting == nil)
        await fixture.wake.waitForRequests(1)
        #expect(fixture.wake.requests.first == 60)
        fixture.now += 60
        fixture.wake.release(0)
        await fixture.wake.waitForRequests(2)
        #expect(model.liveMeeting?.phase == .imminent)
        fixture.now += 300
        fixture.wake.release(1)
        await fixture.wake.waitForRequests(3)
        #expect(model.liveMeeting?.phase == .inProgress)
        fixture.now += 660
        fixture.wake.release(2)
        await fixture.wake.waitForRequests(4)
        #expect(model.liveMeeting == nil)
        #expect(fixture.reads == 1)
        #expect(fixture.alerts == 1)
        model.stopMonitoring()
        fixture.wake.release(3)
    }

    @Test func invalidationDiscardsInFlightDataAndCoalescesPendingReads() async {
        let fixture = CalendarFixture()
        fixture.holdReads = true
        let model = fixture.model(schedule: false)
        let initial = Task { await model.refresh() }
        await fixture.waitUntil { fixture.reads == 1 }
        #expect(model.calendarStatus == .loading)
        fixture.changed?()
        fixture.changed?()
        #expect(model.liveMeeting == nil)
        #expect(fixture.reads == 1)
        fixture.finishRead()
        await fixture.waitUntil { fixture.reads == 2 }
        fixture.values = []
        fixture.finishRead()
        await initial.value
        #expect(fixture.reads == 2)
        #expect(model.events.isEmpty)
        #expect(model.calendarStatus == .ready)
        model.stopMonitoring()
    }

    @Test func revocationClearsPublicationAndARegrantReadsAgain() async {
        let fixture = CalendarFixture()
        fixture.now += 60
        let model = fixture.model(schedule: false)
        await model.refresh()
        #expect(model.liveMeeting != nil)
        fixture.permission = .limited
        model.reconcileCalendar()
        #expect(model.liveMeeting == nil)
        #expect(model.events.isEmpty)
        #expect(fixture.changed == nil)
        #expect(fixture.reads == 1)
        fixture.permission = .granted
        await model.refresh()
        #expect(model.liveMeeting != nil)
        #expect(fixture.reads == 2)
        model.stopMonitoring()
        model.stopMonitoring()
        #expect(model.liveMeeting == nil)
        #expect(fixture.changed == nil)
    }

    @Test func liveAndAgendaShareOneHandoffAndRevalidateAtTheEffect() async throws {
        let fixture = CalendarFixture()
        fixture.now += 60
        let model = fixture.model(schedule: false)
        await model.refresh()
        let meeting = try #require(model.liveMeeting)
        let event = try #require(model.events.first)
        fixture.holdAccess = true
        var collapsed = 0
        let join = Task { await model.joinLiveMeeting(meeting.id, beforeOpening: { collapsed += 1 }) }
        await fixture.waitUntil { fixture.accessWait != nil }
        #expect(model.liveMeeting?.canJoin == false)
        await model.join(event.id, beforeOpening: { collapsed += 1 })
        fixture.permission = .denied
        fixture.finishAccess(with: .granted)
        await join.value
        #expect(fixture.opened.isEmpty)
        #expect(collapsed == 0)
        #expect(model.liveMeeting == nil)
        #expect(model.liveMeetingIssue != nil)
        model.markLiveMeetingIssuePresented()
        model.leaveLiveMeetingContext()
        #expect(model.liveMeetingIssue == nil)
    }

    @Test func anInvalidatedClickCannotOpenTheReplacementMeeting() async throws {
        let fixture = CalendarFixture()
        fixture.now += 60
        let model = fixture.model(schedule: false)
        await model.refresh()
        let first = try #require(model.liveMeeting)
        fixture.holdAccess = true
        var opened = false
        let join = Task { await model.joinLiveMeeting(first.id, beforeOpening: { opened = true }) }
        await fixture.waitUntil { fixture.accessWait != nil }
        fixture.values = [event("replacement", "2026-12-10T14:02:00Z", "2026-12-10T14:10:00Z", meeting: true)]
        fixture.changed?()
        #expect(model.liveMeeting == nil)
        fixture.finishAccess(with: .granted)
        await join.value
        await model.refresh()
        #expect(model.liveMeeting?.id == fixture.values.first?.liveID)
        #expect(model.liveMeetingIssue != nil)
        #expect(fixture.opened.isEmpty)
        #expect(!opened)
    }

    @Test(arguments: [false, true], [false, true])
    func closingTheOriginatingHostDuringPreflightCancelsTheMeetingHandoff(agenda: Bool, revoked: Bool) async throws {
        let fixture = CalendarFixture()
        fixture.now += 60
        let model = fixture.model(schedule: false)
        await model.refresh()
        let meeting = try #require(model.liveMeeting)
        let store = Store(accounts: [], autoRefresh: false, workflow: model)
        defer { store.stopLiveActivities() }
        store.setActivityHost(.notch, visible: true)
        store.setActivityHost(.keyboard, visible: true)
        let keyboard = store.activityHosts[.keyboard]
        let permitsHandoff = store.meetingHandoff(from: .notch)
        let event = try #require(model.events.first)
        fixture.holdAccess = true
        let beforeOpening: () -> Void = { Issue.record("The prior host attempted a handoff") }
        let join = Task {
            if agenda {
                await model.join(event.id, permitsHandoff: permitsHandoff, beforeOpening: beforeOpening)
            } else {
                await model.joinLiveMeeting(meeting.id, permitsHandoff: permitsHandoff, beforeOpening: beforeOpening)
            }
        }
        await fixture.waitUntil { fixture.accessWait != nil }
        store.setActivityHost(.notch, visible: false)
        store.setActivityHost(.notch, visible: true)
        await model.refresh()
        #expect(model.access[.calendar] == .granted)
        if revoked { fixture.permission = .denied }
        fixture.finishAccess(with: fixture.permission)
        await join.value
        #expect(fixture.opened.isEmpty)
        #expect(model.liveMeetingIssue == nil)
        #expect(store.activityHosts[.keyboard] == keyboard)
        if revoked {
            store.reconcileActivities()
            #expect(model.access[.calendar] == .denied)
            #expect(model.events.isEmpty)
            #expect(store.activities.meeting == nil)
            #expect(model.liveMeeting == nil)
        } else {
            #expect(model.liveMeeting?.canJoin == true)
        }
    }

    @Test func sessionReturnAndWakeReuseTheSnapshotWithoutReplayingNotices() async {
        let fixture = CalendarFixture()
        let model = fixture.model(schedule: false)
        await model.refresh()
        model.calendarContextChanged(.sessionInactive)
        #expect(model.events.isEmpty)
        fixture.now += 420
        model.calendarContextChanged(.sessionActive)
        await model.refresh()
        #expect(fixture.reads == 1)
        #expect(model.liveMeeting?.phase == .inProgress)
        model.calendarContextChanged(.woke)
        model.calendarContextChanged(.woke)
        await model.refresh()
        #expect(fixture.reads == 1)
        #expect(fixture.alerts == 0)
        fixture.now -= 360
        model.calendarContextChanged(.clockChanged)
        await model.refresh()
        #expect(fixture.reads == 2)
        #expect(model.liveMeeting?.phase == .imminent)
        #expect(fixture.alerts == 1)
    }

    @Test func failedEventFetchRecoversAndReminderRefreshLeavesCalendarAlone() async {
        let fixture = CalendarFixture()
        fixture.failReads = true
        fixture.now += 60
        let model = fixture.model(schedule: false)
        await model.refresh()
        #expect(model.calendarStatus == .unavailable)
        #expect(model.liveMeeting == nil)
        fixture.failReads = false
        fixture.changed?()
        await model.refresh()
        #expect(model.liveMeeting?.phase == .imminent)
        model.set(.reminders, true)
        await model.refresh(.reminders)
        #expect(fixture.reads == 2)
        #expect(fixture.reminderReads == 1)
        #expect(model.liveMeeting?.phase == .imminent)
    }

    @Test func aDeniedBannerLeavesMeetingAvailableAndOpenFailureStaysLocalToTheRow() async throws {
        let fixture = CalendarFixture()
        fixture.now += 60
        fixture.alertPermission = .denied
        fixture.openSucceeds = false
        let model = fixture.model(schedule: false)
        await model.refresh()
        #expect(fixture.alerts == 0)
        let meeting = try #require(model.liveMeeting)
        await model.joinLiveMeeting(meeting.id, beforeOpening: { #expect(fixture.opened.isEmpty) })
        #expect(fixture.opened == [fixture.values.first?.joinURL])
        #expect(model.issue == nil)
        #expect(model.liveMeetingIssue != nil)
        model.leaveLiveMeetingContext()
        #expect(model.liveMeetingIssue != nil)
        model.markLiveMeetingIssuePresented()
        model.leaveLiveMeetingContext()
        #expect(model.liveMeetingIssue == nil)
    }
}

extension WorkflowCalendarTests {
    @Test(arguments: [ActivityHost.keyboard, .menu, .notch])
    func openingQuotaSurfacesChecksCalendarBeforeRevealingTheTitle(host: ActivityHost) async {
        let fixture = CalendarFixture()
        fixture.now += 60
        let model = fixture.model(schedule: false)
        await model.refresh()
        let store = Store(accounts: [], autoRefresh: false, workflow: model)
        #expect(store.activities.meeting != nil)
        fixture.permission = .denied
        store.setActivityHost(host, visible: true)
        #expect(store.activities.meeting == nil)
        #expect(model.events.isEmpty)
        await model.refresh()
        #expect(fixture.reads == 1)
        store.setActivityHost(host, visible: false)
        fixture.permission = .granted
        store.setActivityHost(host, visible: true)
        await fixture.waitUntil { store.activities.meeting != nil }
        #expect(fixture.reads == 2)
    }

    @Test func asynchronousAuthorizationHidesTheTitleUntilTheNewHostIsVerified() async {
        let fixture = CalendarFixture()
        fixture.now += 60
        let model = fixture.model(schedule: false, synchronousAccess: false)
        await model.refresh()
        let store = Store(accounts: [], autoRefresh: false, workflow: model)
        #expect(store.activities.meeting != nil)
        fixture.holdAccess = true
        store.setActivityHost(.keyboard, visible: true)
        #expect(store.activities.meeting == nil)
        #expect(model.events.isEmpty)
        await fixture.waitUntil { fixture.accessWait != nil }
        fixture.finishAccess(with: .denied)
        await fixture.waitUntil { model.access[.calendar] == .denied }
        #expect(fixture.reads == 1)
    }

    @Test func theStoreRecomputesTheMeetingAtCivilBoundariesWithoutWaitingForTheWakeTask() async {
        let fixture = CalendarFixture()
        fixture.now += 60
        let model = fixture.model()
        await model.refresh()
        let store = Store(accounts: [], autoRefresh: false, workflow: model)
        #expect(store.activities.meeting?.phase == .imminent)
        fixture.now += 300
        store.reconcileActivities()
        #expect(store.activities.meeting?.phase == .inProgress)
        fixture.now += 600
        store.reconcileActivities()
        #expect(store.activities.meeting == nil)
        #expect(fixture.reads == 1)
        model.stopMonitoring()
    }
}

@MainActor
final class CalendarFixture {
    private enum ReadError: Error { case unavailable }
    var now = utc("2026-12-10T14:00:00Z")
    var values = [event("meeting", "2026-12-10T14:06:00Z", "2026-12-10T14:16:00Z", meeting: true)]
    var permission = WorkflowAccess.granted
    var alertPermission = WorkflowAccess.granted
    var holdReads = false
    var failReads = false
    var holdAccess = false
    var reads = 0
    var reminderReads = 0
    var alerts = 0
    var opened: [URL] = []
    var openSucceeds = true
    var changed: (() -> Void)?
    let wake = TemporalSleep<TimeInterval>()
    private var readWait: CheckedContinuation<[WorkflowEvent], Error>?
    var accessWait: CheckedContinuation<WorkflowAccess, Never>?

    func model(schedule: Bool = true, synchronousAccess: Bool = true) -> WorkflowModel {
        let model = WorkflowModel(
            io: WorkflowIO(
                access: { feature in
                    guard feature == .calendar else { return feature == .alerts ? self.alertPermission : .granted }
                    if self.holdAccess {
                        return await withCheckedContinuation { self.accessWait = $0 }
                    }
                    return self.permission
                },
                request: { _ in },
                events: { _ in
                    self.reads += 1
                    if self.failReads { throw ReadError.unavailable }
                    if self.holdReads { return try await withCheckedThrowingContinuation { self.readWait = $0 } }
                    return self.values
                },
                reminders: {
                    self.reminderReads += 1
                    return []
                },
                create: { _ in },
                alert: { self.alerts += 1 },
                open: {
                    self.opened.append($0)
                    return self.openSucceeds
                },
                shortcut: { _ in false },
                calendarAccess: synchronousAccess ? { self.permission } : nil,
                observeEvents: { change in
                    self.changed = change
                    return { self.changed = nil }
                }
            ),
            activity: ActivityFeed().activity,
            now: { self.now },
            calendarSleep: schedule ? wake.sleep : nil
        )
        model.set(.calendar, true)
        model.set(.alerts, true)
        return model
    }

    func finishRead() {
        readWait?.resume(returning: values)
        readWait = nil
    }

    func finishAccess(with status: WorkflowAccess) {
        accessWait?.resume(returning: status)
        accessWait = nil
    }

    func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<1_000 where !condition() { await Task.yield() }
        #expect(condition())
    }
}
