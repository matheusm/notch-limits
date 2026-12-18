import SwiftUI
import Testing
@testable import NotchLimits

extension Snapshots {
    @Test(arguments: NotchAppearance.allCases)
    func liveActivitiesOnEveryHost(appearance: NotchAppearance) async throws {
        defaults.set(appearance.rawValue, forKey: NotchAppearance.preferenceKey)
        let store = await activitySnapshotStore()
        defer { store.stopLiveActivities() }
        let suffix = appearance.rawValue
        try renderNotch(store, name: "live-hardware-expanded-\(suffix)")
        try renderNotch(store, name: "live-floating-expanded-\(suffix)", floating: true)
        store.setActivityHost(.menu, visible: true)
        let menu = ContentView(store: store, launchAtLogin: true, defaults: defaults, activityHost: .menu)
        try Snapshot.render(menu.scrollable(maxHeight: 550), backdrop: false, appearance: nil, name: "live-menu-\(suffix)")
        store.setActivityHost(.menu, visible: false)
        store.setActivityHost(.keyboard, visible: true)
        let keyboard = ContentView(store: store, launchAtLogin: true, defaults: defaults, activityHost: .keyboard)
        try Snapshot.render(window: QuotaPanel.makePanel(keyboard, maxHeight: 550), name: "live-keyboard-\(suffix)")
        store.setActivityHost(.keyboard, visible: false)
        try Snapshot.render(
            InboxSnapshotHost(store: store, appearance: appearance),
            backdrop: false,
            appearance: nil,
            name: "live-inbox-full-\(suffix)"
        )
        store.protectedTools.clearNotices()
        store.reconcileActivities()
        try Snapshot.render(
            InboxSnapshotHost(store: store, appearance: appearance),
            backdrop: false,
            appearance: nil,
            name: "live-inbox-empty-\(suffix)"
        )
        let compactStore = await activitySnapshotStore()
        defer { compactStore.stopLiveActivities() }
        try renderCompactActivities(compactStore, suffix: suffix)
    }

    private func renderCompactActivities(_ store: Store, suffix: String) throws {
        for expected in [NotchHeaderMode.focus, .meeting, .music, .rings] {
            store.reconcileActivities()
            #expect(store.activities.mode == expected)
            #expect(store.activities.hasIndicator)
            for floating in [false, true] {
                let model = NotchModel()
                model.floating = floating
                let view = NotchView(store: store, model: model, openSettings: {}, defaults: defaults)
                    .frame(width: 460)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 10)
                let surface = floating ? "floating" : "hardware"
                try Snapshot.render(view, backdrop: true, appearance: nil, name: "live-\(surface)-\(expected)-\(suffix)")
            }
            switch expected {
            case .focus: store.focusTimer.reset()
            case .meeting: store.workflow?.set(.calendar, false)
            case .music: store.mediaPlayer.setPreferences(enabled: false, source: .music)
            default: break
            }
        }
    }

    func activitySnapshotStore(trackTitle: String = "A long song title for a compact presentation") async -> Store {
        let workflow = await workflowSnapshotModel(meetingLead: 120)
        let baseline = fixtureStore()
        let process = CatalogMediaProcess(pid: 7, identity: NSObject())
        let backend = CatalogMediaTests.backend(process) { _, _, _, _, _ in
            .success(.playback(.playing(CatalogTrack(
                title: trackTitle, subtitle: "An example artist", active: true
            )), playing: true))
        }
        let player = CatalogMediaPlayer(backend: backend)
        defaults.set(true, forKey: CatalogMediaSection.preferenceKey)
        let store = Store(
            accounts: baseline.accounts,
            local: { _ in nil },
            autoRefresh: false,
            workflow: workflow,
            mediaPlayer: player,
            activityDefaults: defaults
        )
        store.usage = baseline.usage
        store.setUpperActivitySurface(true)
        store.setActivityHost(.notch, visible: true)
        store.focusTimer.setOn(true)
        store.focusTimer.start()
        store.protectedTools.setInbox(true)
        let admission = ContinuousClock.now
        for index in 1...6 {
            store.protectedTools.receiveEvent(InboxEvent(
                id: "item-\(index)",
                kind: index.isMultiple(of: 2) ? .command : .download,
                title: tr("Recent activity \(index)", "Atividade recente \(index)", "Actividad reciente \(index)"),
                context: tr("Local task completed", "Tarefa local concluída", "Tarea local completada"),
                admittedAt: admission,
                expiresAt: admission + .seconds(60),
                action: index == 1 ? .revealDownload : nil,
                availability: index == 1 ? .unavailable : .enabled
            ))
        }
        await CatalogMediaTests.waitUntil { store.activities.track != nil }
        return store
    }
}

private struct InboxSnapshotHost: View {
    let store: Store
    let appearance: NotchAppearance
    @FocusState private var keyboard: ActivityControl?
    @AccessibilityFocusState private var accessibility: ActivityControl?

    var body: some View {
        LiveActivityDetail(
            store: store,
            player: store.mediaPlayer,
            host: .notch,
            section: .quotas,
            focus: ActivityFocus(keyboard: $keyboard, accessibility: $accessibility),
            beforeOpening: {},
            navigate: { _ in },
            inboxOpen: .constant(true)
        )
        .padding(12)
        .frame(width: Theme.panelWidth)
        .background(Theme.ground)
        .environment(\.colorScheme, .dark)
        .environment(\.usesLiquidGlass, appearance == .liquidGlass)
    }
}
