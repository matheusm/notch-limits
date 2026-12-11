import AppKit
import Combine

@MainActor
final class ActivityLifecycle {
    private enum Suspension: Hashable { case system, display, session }

    private let store: Store
    private let appState: AppState
    private let resumeCharge: () -> Void
    private weak var notch: NotchController?
    private var observers: [AnyCancellable] = []
    private var suspended: Set<Suspension> = []
    private var finishedLaunching = false
    private var startedMonitoring = false
    private var calendarClockChanged = false

    init(
        store: Store,
        appState: AppState? = nil,
        workspaceCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
        resumeCharge: @escaping () -> Void = {}
    ) {
        self.store = store
        self.appState = appState ?? .shared
        self.resumeCharge = resumeCharge
        observeWorkspace(center: workspaceCenter)
        observe(UserDefaults.didChangeNotification) { [weak self] in self?.store.readActivityPreferences() }
        for name in [NSNotification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange] {
            observe(name) { [weak self] in
                guard let self else { return }
                guard finishedLaunching && suspended.isEmpty else { calendarClockChanged = true; return }
                store.workflow?.calendarContextChanged(.clockChanged)
                store.reconcileActivities()
            }
        }
    }

    func finishLaunching(notch: NotchController? = nil) {
        self.notch = notch
        finishedLaunching = true
        if suspended.isEmpty { apply(active: true) }
    }

    private func observeWorkspace(center: NotificationCenter) {
        let changes: [(Notification.Name, Suspension, Bool)] = [
            (NSWorkspace.willSleepNotification, .system, true),
            (NSWorkspace.didWakeNotification, .system, false),
            (NSWorkspace.screensDidSleepNotification, .display, true),
            (NSWorkspace.screensDidWakeNotification, .display, false),
            (NSWorkspace.sessionDidResignActiveNotification, .session, true),
            (NSWorkspace.sessionDidBecomeActiveNotification, .session, false),
        ]
        for (name, reason, suspend) in changes {
            observe(name, center: center, object: NSWorkspace.shared) { [weak self] in
                self?.change(reason, suspend: suspend)
            }
        }
    }

    private func observe(
        _ name: Notification.Name,
        center: NotificationCenter = .default,
        object: Any? = nil,
        perform: @escaping @MainActor () -> Void
    ) {
        let token = center.addObserver(forName: name, object: object, queue: .main) { _ in
            MainActor.assumeIsolated { perform() }
        }
        observers.append(AnyCancellable { center.removeObserver(token) })
    }

    private func change(_ reason: Suspension, suspend: Bool) {
        let wasActive = suspended.isEmpty
        if suspend { suspended.insert(reason) } else { suspended.remove(reason) }
        let active = suspended.isEmpty
        if finishedLaunching, wasActive != active { apply(active: active) }
    }

    private func apply(active: Bool) {
        if active {
            store.focusTimer.finishIfDue()
            store.focusUtility.updateDeadlines()
        }
        store.setActivitySession(active)
        appState.sessionActive = active
        notch?.setSessionActive(active)
        guard active else {
            if notch != nil { QuotaPanel.shared.dismiss() }
            return
        }
        if !startedMonitoring {
            startedMonitoring = true
            store.workflow?.startMonitoring()
        }
        if calendarClockChanged {
            calendarClockChanged = false
            store.workflow?.calendarContextChanged(.clockChanged)
        }
        store.protectedTools.reconcileNotices()
        store.developerTools.reconcileCommand()
        resumeCharge()
    }

    func stop() {
        finishedLaunching = false
        observers.removeAll()
        if notch != nil { QuotaPanel.shared.dismiss() }
        notch?.stop()
        appState.sessionActive = false
        store.stopLiveActivities()
    }
}
