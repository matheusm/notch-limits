import AppKit
import CoreGraphics

extension AppActivity {
    static func live() -> AppActivity {
        AppActivity(sample: {
            let idle = CGEventType(rawValue: UInt32.max).map {
                CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0)
            }
            return Sample(
                uptime: TimeInterval(DispatchTime.now().uptimeNanoseconds) / 1_000_000_000,
                idle: idle ?? .infinity,
                appID: trackedID(NSWorkspace.shared.frontmostApplication)
            )
        }, observe: monitorWorkspace)
    }

    private static func monitorWorkspace(_ receive: @escaping @MainActor (Event) -> Void) -> () -> Void {
        let workspace = NSWorkspace.shared
        let center = workspace.notificationCenter
        let changes: [(Notification.Name, Event)] = [
            (NSWorkspace.willSleepNotification, .suspend(.system)),
            (NSWorkspace.didWakeNotification, .resume(.system)),
            (NSWorkspace.screensDidSleepNotification, .suspend(.display)),
            (NSWorkspace.screensDidWakeNotification, .resume(.display)),
            (NSWorkspace.sessionDidResignActiveNotification, .suspend(.session)),
            (NSWorkspace.sessionDidBecomeActiveNotification, .resume(.session)),
        ]
        let tokens = changes.map { name, event in
            center.addObserver(forName: name, object: workspace, queue: .main) { _ in
                MainActor.assumeIsolated { receive(event) }
            }
        }
        let activation = center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: workspace, queue: .main
        ) { notice in
            let app = notice.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { receive(.activate(trackedID(app))) }
        }
        let timer = Timer(timeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated { receive(.tick) }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        return {
            timer.invalidate()
            center.removeObserver(activation)
            tokens.forEach { center.removeObserver($0) }
        }
    }

    private static func trackedID(_ app: NSRunningApplication?) -> String? {
        guard let id = app?.bundleIdentifier, !id.isEmpty, id != Bundle.main.bundleIdentifier,
              id != "com.apple.loginwindow", id != "com.apple.ScreenSaver.Engine" else { return nil }
        return id
    }
}
