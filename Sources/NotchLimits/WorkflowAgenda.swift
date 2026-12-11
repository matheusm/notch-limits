import Foundation

struct WorkflowEvent: Equatable, Identifiable {
    let identifier: String
    let title: String
    let source: String
    let start: Date
    let end: Date
    let allDay: Bool
    let joinURL: URL?
    var occurrenceDate: Date?

    var id: String { "\(identifier)|\(start.timeIntervalSinceReferenceDate)" }
    var liveID: String { "\(identifier)|\((occurrenceDate ?? start).timeIntervalSinceReferenceDate)" }
    var displayTitle: String { title.isEmpty ? tr("Untitled event", "Evento sem título", "Evento sin título") : title }
}

struct WorkflowReminder: Identifiable {
    let id: String
    let title: String
    let list: String
    let due: WorkflowDue?
}

struct WorkflowDue {
    let components: DateComponents

    init?(_ components: DateComponents) {
        guard components.year != nil, components.month != nil, components.day != nil else { return nil }
        self.components = components
    }

    var allDay: Bool { components.hour == nil && components.minute == nil && components.second == nil }

    func date(in local: Calendar) -> Date? {
        var calendar = components.calendar ?? Calendar(identifier: .gregorian)
        calendar.timeZone = allDay ? local.timeZone : (components.timeZone ?? local.timeZone)
        var date = components
        date.calendar = nil
        date.timeZone = nil
        return calendar.date(from: date)
    }
}

enum WorkflowAgenda {
    static let meetingLead: TimeInterval = 300

    static func window(now: Date, calendar: Calendar) -> DateInterval {
        let start = calendar.startOfDay(for: now)
        let lastBoundary = calendar.date(byAdding: .day, value: 7, to: start) ?? start
        return DateInterval(start: start, end: calendar.startOfDay(for: lastBoundary))
    }

    static func visible(_ events: [WorkflowEvent], now: Date, until: Date) -> [WorkflowEvent] {
        var seen = Set<String>()
        return events.filter {
            ($0.start >= now || $0.end > now) && $0.start < until && seen.insert($0.id).inserted
        }.sorted {
            ($0.start, $0.title, $0.id) < ($1.start, $1.title, $1.id)
        }
    }

    static func next(in events: [WorkflowEvent], now: Date) -> WorkflowEvent? {
        events.first { !$0.allDay && $0.start >= now }
            ?? events.first { !$0.allDay }
            ?? events.first
    }

    static func queryWindow(now: Date, calendar: Calendar) -> DateInterval {
        let visible = window(now: now, calendar: calendar)
        let previous = calendar.date(byAdding: .day, value: -1, to: visible.start) ?? visible.start
        return DateInterval(start: calendar.startOfDay(for: previous), end: visible.end)
    }

    static func nextMidnight(now: Date, calendar: Calendar) -> Date {
        let start = calendar.startOfDay(for: now)
        let next = calendar.date(byAdding: .day, value: 1, to: start) ?? .distantFuture
        return calendar.startOfDay(for: next)
    }

    static func liveMeeting(in events: [WorkflowEvent], now: Date, canJoin: Bool = true) -> WorkflowMeetingActivity? {
        guard let event = liveEvent(in: events, now: now) else { return nil }
        return WorkflowMeetingActivity(
            id: event.liveID,
            phase: event.start <= now ? .inProgress : .imminent,
            start: event.start,
            end: event.end,
            title: event.displayTitle,
            canJoin: canJoin
        )
    }

    static func liveEvent(in events: [WorkflowEvent], now: Date) -> WorkflowEvent? {
        var seen = Set<String>()
        let eligible = events.filter {
            isTimedMeeting($0) && $0.end > now && $0.start <= now.addingTimeInterval(meetingLead)
                && seen.insert($0.liveID).inserted
        }
        let ongoing = eligible.filter { $0.start <= now }.min {
            $0.start == $1.start ? $0.liveID < $1.liveID : $0.start > $1.start
        }
        return ongoing ?? eligible.min(by: { ($0.start, $0.liveID) < ($1.start, $1.liveID) })
    }

    static func nextBoundary(in events: [WorkflowEvent], now: Date, calendar: Calendar) -> Date {
        let boundaries = events.flatMap { event in
            isTimedMeeting(event) ? [event.start.addingTimeInterval(-meetingLead), event.start, event.end] : [event.end]
        }
        let midnight = nextMidnight(now: now, calendar: calendar)
        return min(midnight, boundaries.filter { $0 > now }.min() ?? midnight)
    }

    private static func isTimedMeeting(_ event: WorkflowEvent) -> Bool {
        !event.allDay && event.start < event.end && meetingURL(event.joinURL) != nil
    }

    static func orderedReminders(_ reminders: [WorkflowReminder], calendar: Calendar) -> [WorkflowReminder] {
        reminders.map { ($0, $0.due?.date(in: calendar) ?? .distantFuture) }
            .sorted { ($0.1, $0.0.title, $0.0.id) < ($1.1, $1.0.title, $1.0.id) }
            .map(\.0)
    }

    static func meetingURL(_ url: URL?) -> URL? {
        guard let url, let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "https", let host = parts.host?.lowercased(),
              parts.user == nil, parts.password == nil, parts.port == nil || parts.port == 443 else { return nil }
        let path = parts.path
        guard !path.split(separator: "/").contains(where: { $0 == ".." || $0 == "." }) else { return nil }
        switch host {
        case "meet.google.com":
            return path.count > 1 ? url : nil
        case "teams.microsoft.com", "teams.live.com", "teams.cloud.microsoft":
            return ["/l/meetup-join/", "/meet/"].contains { path.hasPrefix($0) && path.count > $0.count } ? url : nil
        case "zoom.us", "zoomgov.com",
             _ where host.hasSuffix(".zoom.us") || host.hasSuffix(".zoomgov.com"):
            return ["/j/", "/my/", "/wc/join/"].contains { path.hasPrefix($0) && path.count > $0.count } ? url : nil
        case "webex.com",
             _ where host.hasSuffix(".webex.com"):
            return ["/meet/", "/join/"].contains { path.hasPrefix($0) && path.count > $0.count }
                || path == "/j.php" ? url : nil
        default:
            return nil
        }
    }

    static func meetingURL(explicit: URL?, location: String?, notes: String?) -> URL? {
        if let url = meetingURL(explicit) { return url }
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for text in [location, notes].compactMap({ $0 }) {
            let range = NSRange(text.startIndex..., in: text)
            if let url = detector.matches(in: text, range: range).lazy.compactMap({ meetingURL($0.url) }).first {
                return url
            }
        }
        return nil
    }
}
