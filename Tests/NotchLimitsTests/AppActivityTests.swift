import Testing
@testable import NotchLimits

@MainActor
@Suite struct AppActivityTests {
    @Test func startsOnlyOnExplicitConsentAndPauseStopsSampling() {
        let feed = ActivityFeed()
        let activity = feed.activity
        #expect(activity.phase == .off)
        #expect(feed.reads == 0 && feed.starts == 0)
        activity.start()
        feed.tick(1)
        feed.prepare(2)
        activity.pause()
        #expect(activity.totals == ["example.editor": 2])
        #expect(activity.phase == .paused && feed.stops == 1)
        feed.tick(50)
        #expect(feed.reads == 3)
        activity.start()
        feed.tick(51)
        #expect(activity.totals == ["example.editor": 3])
    }

    @Test func marksSwitchBoundariesAndDiscardsUncertainOrMissingIntervals() {
        let feed = ActivityFeed()
        let activity = feed.activity
        activity.start()
        feed.tick(2, app: "example.browser", boundary: true)
        feed.tick(3, app: "example.browser")
        feed.tick(4, app: "example.chat")
        feed.tick(5, app: nil, boundary: true)
        feed.tick(6, app: "example.editor", boundary: true)
        feed.tick(10)
        feed.tick(11)
        #expect(activity.totals == ["example.editor": 3, "example.browser": 1, "example.chat": 1])
    }

    @Test func clipsInactivityAtTheThresholdAndResumesFromLatestObservedInput() {
        let feed = ActivityFeed()
        feed.prepare(0, idle: 59.5)
        let activity = feed.activity
        activity.start()
        feed.tick(1, idle: 60.5)
        #expect(activity.totals["example.editor"] == 0.5)
        feed.tick(2, idle: 61.5)
        feed.tick(3, idle: 0.25)
        #expect(activity.totals["example.editor"] == 0.75)
        feed.tick(4, idle: 0.25)
        #expect(activity.totals["example.editor"] == 1.75)
    }

    @Test func overlappingSuspensionsDoNotAccrueTimeOrResumeEarly() {
        let feed = ActivityFeed()
        let activity = feed.activity
        activity.start()
        feed.tick(1)
        feed.prepare(2)
        feed.emit?(.suspend(.system))
        #expect(activity.totals["example.editor"] == 2)
        let reads = feed.reads
        feed.emit?(.suspend(.display))
        feed.emit?(.suspend(.session))
        feed.tick(50)
        feed.emit?(.resume(.system))
        feed.emit?(.resume(.display))
        feed.tick(51)
        #expect(feed.reads == reads)
        feed.emit?(.resume(.session))
        feed.tick(52)
        #expect(activity.totals["example.editor"] == 3)
    }

    @Test func callbacksFromAStoppedObservationCannotSuspendAResumedSession() {
        let feed = ActivityFeed()
        let activity = feed.activity
        activity.start()
        let oldObserver = feed.emit
        activity.pause()
        feed.prepare(10)
        activity.start()
        oldObserver?(.suspend(.system))
        feed.tick(11)
        #expect(activity.totals == ["example.editor": 1])
    }

    @Test func clearErasesAppIdentitiesAndRestartsAtTheCurrentBoundary() {
        let feed = ActivityFeed()
        let activity = feed.activity
        activity.start()
        feed.tick(2)
        activity.setGoalApp("example.editor")
        activity.setGoalMinutes(25)
        #expect(activity.goalSeconds == 2)
        #expect(activity.goalMinutes == 25)
        activity.setGoalMinutes(0)
        #expect(activity.goalMinutes == 25)
        feed.prepare(3)
        activity.clear()
        #expect(activity.totals.isEmpty && activity.goalApp == nil && activity.goalSeconds == 0)
        feed.tick(4)
        #expect(activity.totals == ["example.editor": 1])
        activity.end()
        #expect(activity.phase == .off && activity.totals.isEmpty && feed.stops == 1)
    }
}

@MainActor
final class ActivityFeed {
    var emit: ((AppActivity.Event) -> Void)?
    var reads = 0
    var starts = 0
    var stops = 0
    private var current = AppActivity.Sample(uptime: 0, idle: 0, appID: "example.editor")
    lazy var activity = AppActivity(sample: { [weak self] in
        self?.reads += 1
        return self?.current ?? .init(uptime: 0, idle: 0, appID: nil)
    }, observe: { [weak self] receive in
        self?.starts += 1
        self?.emit = receive
        return { [weak self] in
            self?.stops += 1
            self?.emit = nil
        }
    })

    func prepare(_ uptime: Double, app: String? = "example.editor", idle: Double = 0) {
        current = AppActivity.Sample(uptime: uptime, idle: idle, appID: app)
    }

    func tick(_ uptime: Double, app: String? = "example.editor", idle: Double = 0, boundary: Bool = false) {
        prepare(uptime, app: app, idle: idle)
        emit?(boundary ? .activate(app) : .tick)
    }
}
