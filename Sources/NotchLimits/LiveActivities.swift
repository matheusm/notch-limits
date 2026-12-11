import Combine
import Foundation

enum NotchHeaderMode: Equatable {
    case rings, focus, meeting, music, clock
}

struct LiveActivityProjection: Equatable {
    var focus: FocusTimerActivity?
    var meeting: WorkflowMeetingActivity?
    var meetingIssue: String?
    var track: CatalogNowPlaying?
    var inbox = NotificationInboxSnapshot()
    var hasIndicator = false
    var accountCount = 0
    var mode = NotchHeaderMode.rings

    init() {}

    init(
        timers: [FocusTimerActivity],
        preferred: FocusActivity,
        meeting: WorkflowMeetingActivity?,
        meetingIssue: String? = nil,
        track: CatalogNowPlaying?,
        inbox: NotificationInboxSnapshot,
        clockEnabled: Bool,
        accountCount: Int,
        civil: Date,
        instant: ContinuousClock.Instant
    ) {
        let active = timers.filter {
            if case .countingDown(let end) = $0.state { return end > instant }
            return true
        }
        focus = active.first { $0.activity == preferred }
            ?? FocusActivity.allCases.lazy.compactMap { activity in active.first { $0.activity == activity } }.first
        self.meetingIssue = meetingIssue
        self.meeting = meeting.flatMap { $0.start - WorkflowAgenda.meetingLead <= civil && civil < $0.end ? $0 : nil }
        self.track = track.flatMap { instant < $0.validUntil ? $0 : nil }
        if inbox.isEnabled {
            self.inbox = inbox
            self.inbox.items.removeAll { $0.expiresAt <= instant }
            hasIndicator = inbox.indicatorUntil.map { instant < $0 } == true
                && self.inbox.items.contains { !$0.isRead && instant < $0.indicatorUntil }
        }
        self.accountCount = accountCount
        if focus != nil {
            mode = .focus
        } else if self.meeting != nil {
            mode = .meeting
        } else if self.track != nil {
            mode = .music
        } else {
            mode = clockEnabled ? .clock : .rings
        }
    }
}

enum ActivityHost: Hashable {
    case notch, menu, keyboard
}

extension Store {
    func observeLiveActivities() {
        let producers = [
            focusTimer.objectWillChange, focusUtility.objectWillChange, mediaPlayer.objectWillChange,
            protectedTools.objectWillChange, workflow?.objectWillChange,
        ].compactMap { $0 }
        activityObservation = Publishers.MergeMany(producers).sink { [weak self] in
            self?.scheduleActivityProjection()
        }
        reconcileActivities()
    }

    private func scheduleActivityProjection() {
        guard activityProjectionTask == nil else { return }
        // A leitura precisa acontecer depois de @Published e agrupar mudanças síncronas da mesma fonte.
        activityProjectionTask = Task { @MainActor [weak self] in
            guard !Task.isCancelled, let self else { return }
            activityProjectionTask = nil
            reconcileActivities()
        }
    }

    func reconcileActivities() {
        let civil = activityNow()
        let next = LiveActivityProjection(
            timers: [focusTimer.liveTimer].compactMap { $0 } + focusUtility.liveTimers,
            preferred: focusUtility.preferred,
            meeting: activitySessionActive ? workflow?.liveMeeting(at: civil) : nil,
            meetingIssue: activitySessionActive ? workflow?.liveMeetingIssue : nil,
            track: activitySessionActive ? mediaPlayer.nowPlaying : nil,
            inbox: protectedTools.notificationSnapshot,
            clockEnabled: activityDefaults?.bool(forKey: notchClockKey) == true,
            accountCount: accounts.count,
            civil: civil,
            instant: activityInstant()
        )
        if next != activities { activities = next }
    }

    func readActivityPreferences() {
        guard let defaults = activityDefaults else { return }
        let source = defaults.string(forKey: CatalogMediaSection.sourceKey).flatMap(CatalogMediaSource.init(rawValue:)) ?? .music
        mediaPlayer.setPreferences(enabled: defaults.bool(forKey: CatalogMediaSection.preferenceKey), source: source)
        reconcileActivities()
    }

    func setActivityHost(_ host: ActivityHost, visible: Bool) {
        guard !visible || activitySessionActive else { return }
        let previous = activityHosts[host]
        guard (previous != nil) != visible else { return }
        if visible {
            workflow?.reconcileCalendarForPresentation()
            reconcileActivities()
        }
        activityHosts[host] = visible ? UUID() : nil
        if let previous, !visible {
            mediaPlayer.revokeTransport(from: previous)
            setActivityInbox(host, displayedIDs: nil)
            setManualMedia(host, visible: false)
            if activityHosts.isEmpty { workflow?.leaveLiveMeetingContext() }
        }
        updateMediaDemand()
        reconcileActivities()
    }

    func setUpperActivitySurface(_ visible: Bool) {
        upperActivitySurface = visible
        updateMediaDemand()
    }

    func setManualMedia(_ host: ActivityHost, visible: Bool) {
        let current = manualMediaHosts
        if visible, activityHosts[host] != nil { manualMediaHosts.insert(host) } else { manualMediaHosts.remove(host) }
        if current != manualMediaHosts { mediaPlayer.setManualDemand(!manualMediaHosts.isEmpty) }
    }

    func setActivityInbox(_ host: ActivityHost, displayedIDs: Set<String>?) {
        inboxHosts[host] = activityHosts[host] == nil ? nil : displayedIDs
        protectedTools.setInboxPresented(!inboxHosts.isEmpty, displayedIDs: inboxHosts.values.reduce(into: []) { $0.formUnion($1) })
    }

    private func updateMediaDemand() {
        mediaPlayer.setPresentationDemand(upperSurfaceVisible: upperActivitySurface, detailVisible: !activityHosts.isEmpty)
    }

    func meetingHandoff(from host: ActivityHost?) -> () -> Bool {
        guard let host, let origin = activityHosts[host] else { return { false } }
        return { [weak self] in self?.activityHosts[host] == origin }
    }

    func performActivityTransport(host: ActivityHost, id: UUID, action: CatalogTransportAction) {
        guard let generation = activityHosts[host] else { return }
        mediaPlayer.performNowPlaying(id: id, action: action, presentation: generation)
    }

    func activityDestination(_ route: InboxRoute) -> ActivityDestination? {
        switch route {
        case .quota(let id):
            return accounts.contains { $0.id == id } ? .quota(id) : nil
        case .command(let ticket):
            guard activityDefaults?.bool(forKey: DeveloperTools.preferenceKey) == true,
                  developerTools.showCommandResult(ticketID: ticket) else { return nil }
            return .command
        }
    }

    func setActivitySession(_ active: Bool) {
        activitySessionActive = active
        workflow?.calendarContextChanged(active ? .sessionActive : .sessionInactive)
        mediaPlayer.setSessionActive(active)
        protectedTools.setInboxSessionActive(active)
        if !active {
            for host in Array(activityHosts.keys) { setActivityHost(host, visible: false) }
        }
        reconcileActivities()
    }

    func stopLiveActivities() {
        activityObservation?.cancel()
        activityProjectionTask?.cancel()
        activityProjectionTask = nil
        setActivitySession(false)
        periodicRefresh?.cancel()
        periodicRefresh = nil
        mediaPlayer.tearDown()
        protectedTools.stopInbox()
        workflow?.stopMonitoring()
        focusTimer.stopSession()
        focusUtility.stopSession()
        developerTools.reset()
        reconcileActivities()
    }
}

enum ActivityDestination: Hashable {
    case quota(String), command

    var section: QuotaPanelSection {
        switch self {
        case .quota: .quotas
        case .command: .tools
        }
    }
}
