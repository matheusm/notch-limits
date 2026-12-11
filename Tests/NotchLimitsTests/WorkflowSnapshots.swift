import SwiftUI
import Testing
@testable import NotchLimits

extension Snapshots {
    @Test(arguments: NotchAppearance.allCases)
    func sharedWorkflowMeetingRow(appearance: NotchAppearance) async throws {
        let workflow = await workflowSnapshotModel(meetingLead: 120)
        let view = WorkflowMeetingRow(model: workflow, beforeOpening: {}, meeting: workflow.liveMeeting)
            .padding(12)
            .frame(width: 420)
            .background {
                NotchBackdrop(
                    shape: NotchSilhouette(compact: CGSize(width: 112, height: 32), expandedWidth: 420, floating: true, progress: 1),
                    appearance: appearance
                )
            }
            .environment(\.colorScheme, .dark)
        try Snapshot.render(view, backdrop: false, appearance: .aqua, name: "workflow-meeting-row-\(appearance.rawValue)")
    }

    @Test func inProgressWorkflowMeetingShowsAnOpeningFailure() async throws {
        let workflow = await workflowSnapshotModel(meetingLead: -120, opensMeeting: false)
        let meeting = try #require(workflow.liveMeeting)
        await workflow.joinLiveMeeting(meeting.id)
        let view = WorkflowMeetingRow(model: workflow, beforeOpening: {}, meeting: workflow.liveMeeting)
            .padding(12)
            .frame(width: Theme.panelWidth)
            .background(Theme.ground)
            .environment(\.colorScheme, .dark)
        try Snapshot.render(view, backdrop: false, appearance: .aqua, name: "workflow-meeting-row-in-progress-error")
    }

    @Test(arguments: [false, true])
    func workflowInQuotaPanels(onlyActivity: Bool) async throws {
        let feed = activitySnapshotFeed()
        if onlyActivity { feed.activity.pause() }
        let workflow = await workflowSnapshotModel(activity: feed.activity, otherTools: !onlyActivity)
        let baseline = fixtureStore()
        let store = Store(accounts: baseline.accounts, local: { _ in nil }, autoRefresh: false, workflow: workflow)
        store.usage = baseline.usage
        let mode = onlyActivity ? "activity" : "workflow"
        try renderNotch(store, name: "\(mode)-notch", section: .tools)
        try renderNotch(store, name: "\(mode)-floating", floating: true, section: .tools)
        let menu = ContentView(store: store, launchAtLogin: true, defaults: defaults)
            .environment(\.initialQuotaPanelSection, .tools)
        try Snapshot.render(menu, backdrop: false, appearance: .aqua, name: "\(mode)-menu-bar")
        try Snapshot.render(window: QuotaPanel.makePanel(menu, maxHeight: 720), name: "\(mode)-keyboard")
    }

    @Test func workflowReminderEditor() async throws {
        let workflow = await workflowSnapshotModel()
        try Snapshot.render(window: WorkflowReminderWindow.makeWindow(model: workflow), name: "workflow-reminder-editor")
    }

    @Test(arguments: [false, true])
    func workflowInSettings(hasAccess: Bool) async throws {
        let feed = hasAccess ? activitySnapshotFeed() : ActivityFeed()
        let workflow = await workflowSnapshotModel(hasAccess: hasAccess, activity: feed.activity)
        let home = settingsHome()
        let settings = AccountSettings(file: home.file, home: home.dir.path) { _ in }
        settings.reload()
        let view = SettingsView(
            model: settings,
            notifications: notifications(on: false),
            maxHeight: 1800,
            defaults: defaults,
            workflow: workflow,
            initialSection: .tools
        )
        let state = hasAccess ? "granted" : "limited"
        try Snapshot.render(window: SettingsWindow.makeWindow(view), name: "workflow-settings-\(state)")
    }

    private func activitySnapshotFeed() -> ActivityFeed {
        let feed = ActivityFeed()
        feed.activity.start()
        for second in 1...305 { feed.tick(Double(second)) }
        feed.tick(306, app: "example.browser", boundary: true)
        for second in 307...405 { feed.tick(Double(second), app: "example.browser") }
        feed.activity.setGoalApp("example.editor")
        feed.activity.setGoalMinutes(15)
        return feed
    }

    func workflowSnapshotModel(
        hasAccess: Bool = true,
        activity: AppActivity? = nil,
        otherTools: Bool = true,
        meetingLead: TimeInterval = 1_200,
        opensMeeting: Bool = true
    ) async -> WorkflowModel {
        let start = now.addingTimeInterval(meetingLead)
        let day = Calendar.current.dateInterval(of: .day, for: now)
        let values = [
            WorkflowEvent(
                identifier: "review",
                title: "Design review",
                source: "Team calendar",
                start: start,
                end: start.addingTimeInterval(1800),
                allDay: false,
                joinURL: URL(string: "https://meet.google.com/abc-defg-hij")
            ),
            WorkflowEvent(
                identifier: "planning",
                title: "Planning day",
                source: "Team calendar",
                start: day?.start ?? now,
                end: day?.end ?? now,
                allDay: true,
                joinURL: nil
            ),
        ]
        let model = WorkflowModel(
            io: WorkflowIO(
                access: { feature in
                    if hasAccess { return .granted }
                    return feature == .reminders ? .denied : .needsAccess
                },
                request: { _ in },
                events: { _ in values },
                reminders: { [WorkflowReminder(id: "draft", title: "Review release notes", list: "Personal", due: nil)] },
                create: { _ in },
                alert: {},
                open: { _ in opensMeeting },
                shortcut: { _ in true },
                calendarAccess: { hasAccess ? .granted : .needsAccess }
            ),
            activity: activity ?? ActivityFeed().activity,
            now: { now }
        )
        if otherTools {
            for feature in WorkflowFeature.allCases { model.set(feature, true) }
            model.setFocusShortcut("Work Focus")
            await model.refresh()
        }
        return model
    }
}
