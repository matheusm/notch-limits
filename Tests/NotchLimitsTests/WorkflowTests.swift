import Foundation
import Testing
@testable import NotchLimits

@MainActor
@Suite struct WorkflowTests {
    @Test func liveMeetingsChangeAtExactBoundariesAndPreferTheLatestOngoingStart() {
        let now = utc("2026-12-10T00:05:00Z")
        let overnight = event("overnight", "2026-12-09T23:00:00Z", "2026-12-10T00:16:00Z", meeting: true)
        let soon = event("b", "2026-12-10T00:10:00Z", "2026-12-10T00:20:00Z", meeting: true)
        let tie = event("a", "2026-12-10T00:10:00Z", "2026-12-10T00:20:00Z", meeting: true)
        let allDay = event("all", "2026-12-10T00:01:00Z", "2026-12-11T00:00:00Z", meeting: true, allDay: true)
        let noLink = event("no-link", "2026-12-10T00:04:00Z", "2026-12-10T00:18:00Z")
        let values = [soon, overnight, tie, tie, allDay, noLink]
        #expect(WorkflowAgenda.liveMeeting(in: [soon], now: now.addingTimeInterval(-1)) == nil)
        #expect(WorkflowAgenda.liveMeeting(in: [soon], now: now)?.phase == .imminent)
        #expect(WorkflowAgenda.liveMeeting(in: values, now: now)?.id == overnight.liveID)
        #expect(WorkflowAgenda.liveMeeting(in: values, now: soon.start)?.id == tie.liveID)
        #expect(WorkflowAgenda.liveMeeting(in: values, now: soon.start)?.phase == .inProgress)
        #expect(WorkflowAgenda.liveMeeting(in: values, now: soon.end) == nil)
    }

    @Test func movedOccurrenceKeepsIdentityAndTheQueryStartsOnThePreviousCivilDay() throws {
        let original = utc("2026-03-08T17:00:00Z")
        let first = event("series", "2026-03-08T17:00:00Z", "2026-03-08T17:30:00Z", meeting: true, occurrenceDate: original)
        let moved = event("series", "2026-03-08T18:00:00Z", "2026-03-08T18:30:00Z", meeting: true, occurrenceDate: original)
        let next = event("series", "2026-03-15T18:00:00Z", "2026-03-15T18:30:00Z", meeting: true)
        #expect(first.liveID == moved.liveID)
        #expect(first.liveID != next.liveID)
        #expect(first.id != moved.id)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        for (date, previous, midnight) in [
            ("2026-03-08T05:00:00Z", "2026-03-07T05:00:00Z", "2026-03-09T04:00:00Z"),
            ("2026-11-01T04:00:00Z", "2026-10-31T04:00:00Z", "2026-11-02T05:00:00Z"),
        ] {
            #expect(WorkflowAgenda.queryWindow(now: utc(date), calendar: calendar).start == utc(previous))
            #expect(WorkflowAgenda.nextMidnight(now: utc(date), calendar: calendar) == utc(midnight))
        }
    }
    @Test func eventWindowKeepsOngoingAndRecurringOccurrencesAcrossDaylightSaving() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let now = utc("2026-03-08T04:50:00Z")
        let window = WorkflowAgenda.window(now: now, calendar: calendar)
        #expect(window.start == utc("2026-03-07T05:00:00Z"))
        #expect(window.end == utc("2026-03-14T04:00:00Z"))
        let ongoing = event("ongoing", "2026-03-08T04:45:00Z", "2026-03-08T05:15:00Z")
        let first = event("repeat", "2026-03-08T05:01:00Z", "2026-03-08T05:20:00Z")
        let second = event("repeat", "2026-03-09T05:01:00Z", "2026-03-09T05:20:00Z")
        let finished = event("finished", "2026-03-08T04:00:00Z", "2026-03-08T04:50:00Z")
        #expect(WorkflowAgenda.visible([second, finished, first, ongoing, first], now: now, until: window.end) == [
            ongoing, first, second,
        ])
        #expect(first.id != second.id)
    }

    @Test func dayWindowEndsAtMidnightEvenIfTheFirstDayStartsAtOneAM() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Sao_Paulo"))
        let window = WorkflowAgenda.window(now: utc("2018-11-04T12:00:00Z"), calendar: calendar)
        #expect(window.start == utc("2018-11-04T03:00:00Z"))
        #expect(window.end == utc("2018-11-11T02:00:00Z"))
    }

    @Test func nextEventPrefersAnUpcomingMeetingOverAnOngoingItem() {
        let now = utc("2026-12-10T14:00:00Z")
        let allDay = event("all-day", "2026-12-10T00:00:00Z", "2026-12-11T00:00:00Z", allDay: true)
        let ongoing = event("ongoing", "2026-12-10T13:00:00Z", "2026-12-10T14:20:00Z")
        let next = event("next", "2026-12-10T14:10:00Z", "2026-12-10T14:20:00Z")
        #expect(WorkflowAgenda.next(in: [allDay, ongoing, next], now: now) == next)
        #expect(WorkflowAgenda.next(in: [allDay, ongoing], now: now) == ongoing)
    }

    @Test func joinLinkRejectsUntrustedSchemesHostsAndCredentials() {
        for link in [
            "http://meet.google.com/abc", "https://meet.google.com.evil.invalid/abc",
            "https://evil@meet.google.com/abc", "https://meet.google.com:444/abc",
            "file:///tmp/demo", "https://teams.microsoft.com/", "https://zoom.us/oauth/authorize",
        ] {
            #expect(WorkflowAgenda.meetingURL(URL(string: link)) == nil)
        }
        let link = URL(string: "https://teams.microsoft.com/l/meetup-join/123?context=abc")
        #expect(WorkflowAgenda.meetingURL(link) == link)
        #expect(WorkflowAgenda.meetingURL(URL(string: "https://example.zoom.us/j/123")) != nil)
    }

    @Test func datesPreserveFloatingDaysAndExplicitTimeZones() throws {
        let zone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let day = DateComponents(year: 2026, month: 12, day: 10)
        let timed = DateComponents(timeZone: TimeZone(secondsFromGMT: 3600), year: 2026, month: 12, day: 10, hour: 9)
        #expect(WorkflowDue(day)?.date(in: calendar) == utc("2026-12-10T08:00:00Z"))
        #expect(WorkflowDue(day)?.allDay == true)
        #expect(WorkflowDue(timed)?.date(in: calendar) == utc("2026-12-10T08:00:00Z"))
        #expect(WorkflowDue(timed)?.allDay == false)
        #expect(WorkflowDue(DateComponents(hour: 9)) == nil)
    }

    @Test func enablingAndRefreshingNeverRequestsAccessOrReadsDeniedData() async {
        let fixture = WorkflowFixture()
        let model = fixture.model()
        await model.refresh()
        model.set(.calendar, true)
        model.set(.reminders, true)
        await model.refresh()
        #expect(fixture.requests.isEmpty)
        #expect(fixture.eventReads == 0)
        #expect(fixture.reminderReads == 0)
        await model.request(.calendar)
        #expect(fixture.requests == [.calendar])
        #expect(fixture.eventReads == 0)
        #expect(model.access[.calendar] == .denied)
    }

    @Test func writesRequireExplicitCreationAndFreshRemindersAuthorization() async {
        let fixture = WorkflowFixture()
        fixture.permissions[.reminders] = .granted
        let model = fixture.model()
        model.set(.reminders, true)
        await model.refresh()
        #expect(fixture.written.isEmpty)
        #expect(await model.createReminder("  Pick up parcel  "))
        #expect(fixture.written == ["Pick up parcel"])
        #expect(!(await model.createReminder("  ")))
        fixture.permissions[.reminders] = .denied
        #expect(!(await model.createReminder("A second reminder")))
        #expect(fixture.written == ["Pick up parcel"])
        #expect(model.reminders.isEmpty)
    }

    @Test func meetingAlertsRequireOptInAndDeduplicateEachTimedOccurrence() async {
        let fixture = WorkflowFixture()
        fixture.now = utc("2026-12-10T14:00:00Z")
        fixture.permissions = [.calendar: .granted, .alerts: .granted]
        let first = event("weekly", "2026-12-10T14:04:00Z", "2026-12-10T14:20:00Z", meeting: true)
        let second = event("weekly", "2026-12-10T14:08:00Z", "2026-12-10T14:22:00Z", meeting: true)
        let allDay = event("all", "2026-12-10T14:03:00Z", "2026-12-11T14:03:00Z", meeting: true, allDay: true)
        fixture.events = [first, second, allDay]
        let model = fixture.model()
        model.set(.calendar, true)
        await model.refresh()
        #expect(fixture.alerts == 0)
        model.set(.alerts, true)
        await model.refresh()
        await model.refresh()
        #expect(fixture.alerts == 1)
        fixture.now = utc("2026-12-10T14:05:00Z")
        await model.refresh()
        #expect(fixture.alerts == 2)
        model.set(.calendar, false)
        #expect(model.events.isEmpty)
    }

    @Test func joinAndFocusOnlyUseExplicitActions() async {
        let fixture = WorkflowFixture()
        fixture.permissions[.calendar] = .granted
        let meeting = event("meeting", "2026-12-10T14:00:00Z", "2026-12-10T14:20:00Z", meeting: true)
        fixture.events = [meeting]
        let model = fixture.model()
        model.set(.calendar, true)
        await model.refresh()
        #expect(fixture.opened.isEmpty)
        #expect(model.activity.phase == .off)
        var collapsed = false
        await model.join(meeting.id, beforeOpening: {
            #expect(fixture.opened.isEmpty)
            collapsed = true
        })
        #expect(collapsed)
        #expect(fixture.opened == [meeting.joinURL])
        fixture.permissions[.calendar] = .denied
        await model.join(meeting.id)
        #expect(fixture.opened == [meeting.joinURL])
        #expect(model.events.isEmpty)
        model.setFocusShortcut("--help")
        #expect(!(await model.runFocus()))
        model.setFocusShortcut("  Work Focus  ")
        #expect(await model.runFocus())
        #expect(fixture.shortcuts == ["Work Focus"])
    }
}

func utc(_ string: String) -> Date {
    ISO8601DateFormatter().date(from: string)!
}

func event(
    _ id: String, _ start: String, _ end: String, meeting: Bool = false, allDay: Bool = false, occurrenceDate: Date? = nil
) -> WorkflowEvent {
    WorkflowEvent(
        identifier: id,
        title: "Project sync",
        source: "Work",
        start: utc(start),
        end: utc(end),
        allDay: allDay,
        joinURL: meeting ? URL(string: "https://meet.google.com/example") : nil,
        occurrenceDate: occurrenceDate
    )
}

@MainActor
private final class WorkflowFixture {
    let activity = ActivityFeed()
    var now = utc("2026-12-10T14:00:00Z")
    var permissions: [WorkflowFeature: WorkflowAccess] = [:]
    var events: [WorkflowEvent] = []
    var requests: [WorkflowFeature] = []
    var eventReads = 0
    var reminderReads = 0
    var written: [String] = []
    var alerts = 0
    var opened: [URL?] = []
    var shortcuts: [String] = []

    func model() -> WorkflowModel {
        WorkflowModel(
            io: WorkflowIO(
                access: { self.permissions[$0] ?? .needsAccess },
                request: { self.requests.append($0); self.permissions[$0] = .denied },
                events: { _ in self.eventReads += 1; return self.events },
                reminders: {
                    self.reminderReads += 1
                    return [WorkflowReminder(id: "parcel", title: "Parcel", list: "Personal", due: nil)]
                },
                create: { self.written.append($0) },
                alert: { self.alerts += 1 },
                open: { self.opened.append($0); return true },
                shortcut: { self.shortcuts.append($0); return true }
            ),
            activity: activity.activity,
            now: { self.now }
        )
    }
}
