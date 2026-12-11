import AppKit
import Testing
@testable import NotchLimits

@MainActor
struct ActivityLifecycleTests {
    @Test func inactiveLaunchWaitsForAllSuspensionsBeforeStartingCalendar() async {
        let fixture = CalendarFixture()
        let workflow = fixture.model(schedule: false)
        let store = Store(accounts: [], autoRefresh: false, workflow: workflow, activitySessionActive: false)
        let center = NotificationCenter()
        let appState = AppState()
        let lifecycle = ActivityLifecycle(store: store, appState: appState, workspaceCenter: center)
        defer { lifecycle.stop() }
        let workspace = NSWorkspace.shared
        center.post(name: NSWorkspace.sessionDidResignActiveNotification, object: workspace)
        lifecycle.finishLaunching()
        #expect(!appState.sessionActive)
        #expect(fixture.reads == 0)
        center.post(name: NSWorkspace.willSleepNotification, object: workspace)
        center.post(name: NSWorkspace.sessionDidBecomeActiveNotification, object: workspace)
        #expect(!store.activitySessionActive)
        #expect(fixture.reads == 0)
        center.post(name: NSWorkspace.didWakeNotification, object: workspace)
        await fixture.waitUntil { fixture.reads == 1 }
        #expect(appState.sessionActive)
        #expect(store.activitySessionActive)
        center.post(name: NSWorkspace.screensDidSleepNotification, object: workspace)
        #expect(!store.activitySessionActive)
        center.post(name: NSWorkspace.screensDidWakeNotification, object: workspace)
        #expect(store.activitySessionActive)
        await workflow.refresh()
        #expect(fixture.reads == 1)
    }
}

extension ActivityLifecycleTests {
    @Test func upperOrderOutAndOcclusionWithdrawOnlyUpperPlaybackDemand() {
        _ = NSApplication.shared
        let defaults = UserDefaults(suiteName: "activity-window-\(UUID())")!
        defaults.set(true, forKey: showFloatingQuotaPanelKey)
        let store = Store(accounts: [], autoRefresh: false)
        let panel = OcclusionFixturePanel(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        let notch = NotchController(store: store, defaults: defaults, appState: AppState(), panel: panel)
        defer { notch.stop(); store.stopLiveActivities() }
        #expect(panel.isVisible)
        #expect(store.upperActivitySurface)
        store.setActivityHost(.keyboard, visible: true)
        panel.orderOut(nil)
        panel.publishOcclusion()
        #expect(!store.upperActivitySurface)
        #expect(store.activityHosts[.keyboard] != nil)
        panel.orderFrontRegardless()
        panel.publishOcclusion()
        #expect(store.upperActivitySurface)
        panel.displayed = false
        panel.publishOcclusion()
        #expect(!store.upperActivitySurface)
        #expect(store.activityHosts[.keyboard] != nil)
        panel.displayed = true
        panel.publishOcclusion()
        #expect(store.upperActivitySurface)
    }

    @Test func orderedOutNotchStopsRequestingHeaderTicks() {
        _ = NSApplication.shared
        let defaults = UserDefaults(suiteName: "header-window-\(UUID())")!
        defaults.set(true, forKey: showFloatingQuotaPanelKey)
        let store = Store(accounts: [], autoRefresh: false)
        let panel = OcclusionFixturePanel(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        let notch = NotchController(store: store, defaults: defaults, appState: AppState(), panel: panel)
        defer { notch.stop(); store.stopLiveActivities() }
        store.focusTimer.setOn(true)
        store.focusTimer.start()
        store.reconcileActivities()
        #expect(notch.model.headerUpdates(for: store.activities) == .seconds)
        panel.orderOut(nil)
        panel.publishOcclusion()
        #expect(!store.upperActivitySurface)
        #expect(notch.model.headerUpdates(for: store.activities) == .static)
        panel.orderFrontRegardless()
        panel.publishOcclusion()
        #expect(notch.model.headerUpdates(for: store.activities) == .seconds)
    }
}

private final class OcclusionFixturePanel: NSPanel {
    var displayed = true
    override var occlusionState: NSWindow.OcclusionState { displayed ? .visible : [] }

    func publishOcclusion() {
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: self)
    }
}
