import AppKit
import Testing
@testable import NotchLimits

@MainActor
@Suite(.serialized)
struct KeyboardPresentationTests {
    @Test(arguments: [false, true])
    func offscreenKeyboardRevokesDemandAndRevalidatesWhenItReturns(otherHost: Bool) async throws {
        _ = NSApplication.shared
        let fixture = CalendarFixture()
        fixture.now += 60
        let workflow = fixture.model(schedule: false)
        await workflow.refresh()
        let process = CatalogMediaProcess(pid: 7, identity: NSObject())
        let backend = CatalogMediaTests.backend(process) { _, _, _, _, _ in
            .success(.playback(.playing(CatalogMediaTests.song), playing: true))
        }
        let player = CatalogMediaPlayer(backend: backend)
        player.setPreferences(enabled: true, source: .music)
        let store = Store(accounts: [], autoRefresh: false, workflow: workflow, mediaPlayer: player)
        let keyboard = QuotaPanel(isOnScreen: { $0.isVisible })
        defer { keyboard.dismiss(); store.stopLiveActivities() }
        keyboard.openFromSettings(store: store, collapseNotch: {})
        let panel = try #require(keyboard.panel)
        let original = panel.frame.origin
        let origin = try #require(store.activityHosts[.keyboard])
        if otherHost { store.setActivityHost(.menu, visible: true) }
        let menu = store.activityHosts[.menu]
        await CatalogMediaTests.waitUntil { player.nowPlaying != nil }
        let action = store.meetingHandoff(from: .keyboard)
        let meeting = try #require(store.activities.meeting)
        fixture.holdAccess = true
        let join = Task {
            await workflow.joinLiveMeeting(meeting.id, permitsHandoff: action, beforeOpening: {
                Issue.record("Hidden keyboard tried to open the meeting")
            })
        }
        await fixture.waitUntil { fixture.accessWait != nil }
        let farRight = try #require(NSScreen.screens.map { $0.frame.maxX }.max())
        move(panel, to: NSPoint(x: farRight + 300, y: original.y))
        #expect(panel.isVisible)
        #expect(store.activityHosts[.keyboard] == nil)
        #expect(store.activityHosts[.menu] == menu)
        #expect((player.nowPlaying != nil) == otherHost)
        fixture.finishAccess(with: .granted)
        await join.value
        #expect(fixture.opened.isEmpty)
        fixture.permission = .denied
        move(panel, to: original)
        #expect(store.activityHosts[.keyboard] != nil)
        #expect(store.activityHosts[.keyboard] != origin)
        #expect(store.activities.meeting == nil)
        #expect(workflow.events.isEmpty)
        #expect(fixture.reads == 1)
        #expect(store.activityHosts[.menu] == menu)
        panel.orderOut(nil)
        #expect(store.activityHosts[.keyboard] == nil)
        #expect(store.activityHosts[.menu] == menu)
    }

    private func move(_ panel: NSWindow, to origin: NSPoint) {
        panel.setFrameOrigin(origin)
        NotificationCenter.default.post(name: NSWindow.didMoveNotification, object: panel)
    }
}
